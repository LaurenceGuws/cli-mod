"""Exercise generated Nushell completion, bounded capture and actual Reedline argv."""
import errno
import fcntl
import json
import os
import pathlib
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time

from pty_io import send

PROBE = pathlib.Path(sys.argv[1]).resolve()
PROGRAM = PROBE.name
PROMPT = b"CLI_MOD_PROMPT> "
MARKER = b"CLI_MOD_ARGV:"
DYNAMIC = "Synthetic dynamic candidate"

def literal(value):
    return value if re.fullmatch(r"[A-Za-z0-9_-]+", value) else json.dumps(value, ensure_ascii=False)

def record(value, description=DYNAMIC):
    return {"value": literal(value), "description": description}

def run(nu, env, config, code):
    result = subprocess.run(
        [nu, "--no-config-file", "--no-history", "--config-home", config, "-c", code],
        env=env, capture_output=True, text=True, timeout=5,
    )
    if result.returncode or result.stderr:
        raise AssertionError((code, result.returncode, result.stdout[:500], result.stderr))
    return result.stdout

def query(nu, env, config, init, line):
    output = run(nu, env, config, init + "; " + json.dumps(line, ensure_ascii=False)
                 + " | commandline complete --detailed | select value description | to json -r")
    return json.loads(output)

def read_until(fd, marker, seconds=6):
    """Answer Reedline's terminal cursor queries while awaiting an actual receipt."""
    deadline = time.monotonic() + seconds
    data = bytearray()
    scan = 0
    while marker not in data:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise AssertionError(f"Reedline timeout waiting for {marker!r}: {bytes(data[-2000:])!r}")
        try:
            chunk = os.read(fd, 65536)
        except OSError as exc:
            if exc.errno != errno.EIO:
                raise
            raise AssertionError(f"PTY closed: {bytes(data[-2000:])!r}") from exc
        if not chunk:
            raise AssertionError(f"PTY EOF: {bytes(data[-2000:])!r}")
        data.extend(chunk)
        if len(data) > 1024 * 1024:
            raise AssertionError("PTY output exceeded test budget")
        while (index := data.find(b"\x1b[6n", scan)) >= 0:
            os.write(fd, b"\x1b[1;1R")
            scan = index + 4
    return bytes(data)

def inserted(fd, line, expected, replacement, cursor="", allow_known_suffix=False):
    send(fd, PROGRAM + " " + line + cursor + "\t")
    read_until(fd, literal(replacement).encode())
    send(fd, "\r")
    output = read_until(fd, MARKER)
    tail = output.split(MARKER, 1)[1]
    if PROMPT not in tail:
        tail += read_until(fd, PROMPT)
    actual = json.loads(tail.splitlines()[0])
    if allow_known_suffix and actual == [*expected[:-1], expected[-1] + "ar"]:
        return False
    if actual != expected:
        raise AssertionError(f"{line!r}: {actual!r} != {expected!r}; {output[-1000:]!r}")
    return True

def main():
    nu = shutil.which("nu")
    if not nu or not shutil.which("bash"):
        raise RuntimeError("Nushell and the explicit Bash capture dependency are required")
    env = os.environ.copy()
    env.update(PATH=str(PROBE.parent) + ":" + env.get("PATH", ""),
               TERM="xterm", LC_ALL="C.UTF-8")
    with tempfile.TemporaryDirectory(prefix="nu-test-", dir=".zig-cache") as temporary:
        directory = pathlib.Path(temporary).resolve()
        script = directory / "completion.nu"
        script.write_bytes(subprocess.check_output([str(PROBE), "nu-script"], env=env, timeout=5))
        config = str(directory / "config")
        source = "source " + json.dumps(str(script))
        # Source only defines functions. The caller owns the global dispatcher.
        init = source + (
            '; $env.config.completions.external.completer = {|place| '
            'if $place.command.0? == "' + PROGRAM + '" { cli-mod complete ' + PROGRAM + ' $place } '
            'else { [{value: "other-provider", description: "Unrelated completion"}] } }'
        )
        unchanged = run(nu, env, config,
            '$env.config.completions.external.completer = {|place| ["original"]}; '
            + source + '; "unrelated o" | commandline complete | to json -r')
        if json.loads(unchanged) != ["original"]:
            raise AssertionError("sourcing changed the previous external completer")
        other = query(nu, env, config, init, "unrelated o")
        if other != [record("other-provider", "Unrelated completion")]:
            raise AssertionError(other)
        direct = run(nu, env, config, source + "; " + PROGRAM + ' win f --agent="operator one"')
        if json.loads(direct.split("CLI_MOD_ARGV:", 1)[1]) != ["win", "f", "--agent=operator one"]:
            raise AssertionError("source changed ordinary external argv")

        cases = [
            ("capt", [record("capture", "Capture a region")]),
            ("win f --ag", [record("--agent", "Agent name")]),
            ('-s "socket path" win f --ag', [record("--agent", "Agent name")]),
            ('apps "Alpha E', [record("Alpha Editor")]),
            ("apps 'Alpha E", [record("Alpha Editor")]),
            ("apps r#'Alpha E", [record("Alpha Editor")]),
            ('win f --agent="operator o', [record("--agent=operator one")]),
            ("win f --agent='operator o", [record("--agent=operator one")]),
            ("win f --agent ", [record("operator one"), record('operator\'s "desk"')]),
            ("apps Alpha", [record(v) for v in (
                "Alpha Editor", 'Alpha\'s "Editor"', "Alpha $(printf inert)", "Alpha;*", "Alpha 日本語")]),
            ('apps "" Dollar', [record("Dollar $(printf SUBSTITUTED)")]),
            ('apps "Unicode 日', [record("Unicode 日本語")]),
            ("apps Space", [record("Space trailing ")]),
            ("apps Fish", [record("Fish (printf SUBSTITUTED)")]),
            ("apps Testedge", [record("Testedge-candidate", "a" * (65536 - len("Testedge-candidate") - 2))]),
            ("apps Testedgecount", [record(f"Testedgecount-{i}", "") for i in range(256)]),
        ]
        for line, expected in cases:
            actual = query(nu, env, config, init, PROGRAM + " " + line)
            if actual != expected:
                raise AssertionError((line, repr(actual)[:1000], repr(expected)[:1000]))
        root = query(nu, env, config, init, PROGRAM + " ")
        if record("apps", "Open an application") not in root or record("Alpha Editor") not in root:
            raise AssertionError(root)
        refusals = [
            "apps Testfail", "apps Testmalformed", "apps Testpartial", "apps Testnul",
            "apps Testbadutf8", "apps Testlarge", "apps Testcount", "apps Testcontrol",
            "apps Glob* Dollar", "apps $env.HOME Dollar", "apps (print inert) Dollar",
            "apps {Dollar,Fish} Dollar", "apps `Dollar` Fish", "apps a\\ Dollar",
            "launch -- Dollar",
        ]
        for line in refusals:
            actual = query(nu, env, config, init, PROGRAM + " " + line)
            if actual:
                raise AssertionError((line, actual))
        print(f"Nu native query: {len(cases)+1}/{len(cases)+1} candidate cases; "
              f"{len(refusals)}/{len(refusals)} refusal cases; 3/3 composition cases PASS", flush=True)

        interactive = init + (
            '; $env.PROMPT_COMMAND = {|| "CLI_MOD_PROMPT> "}; '
            '$env.PROMPT_COMMAND_RIGHT = {|| ""}; $env.PROMPT_INDICATOR = ""; '
            '$env.config.show_banner = false'
        )
        pid, fd = pty.fork()
        if pid == 0:
            os.execve(nu, [nu, "--no-config-file", "--no-history", "--config-home", config, "-e", interactive], env)
        try:
            fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 28, 160, 0, 0))
            read_until(fd, PROMPT)
            insertions = [
                ("capt", ["capture"]),
                ("win f --ag", ["win", "f", "--agent"]),
                ('-s "socket path" win f --ag', ["-s", "socket path", "win", "f", "--agent"]),
                ('apps "Alpha E', ["apps", "Alpha Editor"]),
                ("apps 'Alpha E", ["apps", "Alpha Editor"]),
                ("apps r#'Alpha E", ["apps", "Alpha Editor"]),
                ('apps "" Dollar', ["apps", "", "Dollar $(printf SUBSTITUTED)"]),
                ('win f --agent="operator o', ["win", "f", "--agent=operator one"]),
                ("win f --agent='operator o", ["win", "f", "--agent=operator one"]),
                ("apps Colon:v", ["apps", "Colon:value"]),
                ("apps Equals=v", ["apps", "Equals=value"]),
                ("apps Fish", ["apps", "Fish (printf SUBSTITUTED)"]),
                ('apps "Fish', ["apps", "Fish (printf SUBSTITUTED)"]),
                ("apps 'Fish", ["apps", "Fish (printf SUBSTITUTED)"]),
                ("apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"]),
                ('apps "Dollar', ["apps", "Dollar $(printf SUBSTITUTED)"]),
                ("apps 'Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"]),
                ("apps Backtick", ["apps", "Backtick \x60printf SUBSTITUTED\x60"]),
                ("apps Bang", ["apps", "Bang!missing"]),
                ("apps Quote", ["apps", 'Quote "ending"']),
                ('apps "Quote', ["apps", 'Quote "ending"']),
                ("apps 'Single", ["apps", "Single'ending'"]),
                ("apps Slash", ["apps", "Slash \\path"]),
                ("apps Hash", ["apps", "Hash #literal"]),
                ("apps Semi", ["apps", "Semi; printf SUBSTITUTED"]),
                ("apps Glob", ["apps", "Glob *literal?"]),
                ('apps "Unicode 日', ["apps", "Unicode 日本語"]),
                ("apps Space", ["apps", "Space trailing "]),
                ("apps -- Dollar", ["apps", "--", "Dollar $(printf SUBSTITUTED)"]),
            ]
            for line, expected in insertions:
                inserted(fd, line, expected, expected[-1])
            inserted(fd, "apps Dollar suffix",
                     ["apps", "Dollar $(printf SUBSTITUTED)", "suffix"],
                     "Dollar $(printf SUBSTITUTED)", "\x02" * 7)
            print(f"Nu Reedline: {len(insertions)+1}/{len(insertions)+1} token-boundary insertions PASS", flush=True)
            # Not a claimed qualification case. Nu 0.117 exposes only a prefix
            # even inline, and may append unseen bytes inside the edited token.
            whole = inserted(fd, "apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"],
                             "Dollar $(printf SUBSTITUTED)", "\x02" * 2, allow_known_suffix=True)
            print("Nu mid-token observation: " + ("whole token replaced" if whole else
                  "native hidden suffix retained; unsupported insertion context"))
        finally:
            try:
                os.kill(pid, signal.SIGHUP)
            except ProcessLookupError:
                pass
            os.close(fd)
            os.waitpid(pid, 0)

if __name__ == "__main__":
    main()
