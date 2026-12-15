"""Qualify native Fish candidate descriptions and actual insertion in a private PTY."""
import json
import os
import pathlib
import pty
import shutil
import signal
import subprocess
import sys

from pty_io import read_until, send

PROBE = pathlib.Path(sys.argv[1]).resolve()
PROGRAM = PROBE.name
PROMPT = b"CLI_MOD_PROMPT> "
MARKER = b"CLI_MOD_ARGV:"
BUFFER = b"CLI_MOD_BUFFER:"
DYNAMIC = "Synthetic dynamic candidate"

def query(fish, env, line):
    script = 'command ' + PROGRAM + ' fish-script | source; complete -C "$argv[1]"'
    result = subprocess.run(
        [fish, "--no-config", "--private", "-c", script, "--", line],
        env=env, capture_output=True, text=True, timeout=5,
    )
    if result.returncode != 0 or result.stderr:
        raise AssertionError((line, result.returncode, result.stdout, result.stderr))
    return result.stdout.splitlines()

def inserted(fd, line, expected, cursor=""):
    send(fd, PROGRAM + " " + line + cursor + "\t\r")
    output = read_until(fd, MARKER)
    tail = output.split(MARKER, 1)[1]
    if PROMPT not in tail:
        tail += read_until(fd, PROMPT)
    actual = json.loads(tail.splitlines()[0])
    if actual != expected:
        raise AssertionError(f"{line!r}: {actual!r} != {expected!r}; {output!r}")

def refused(fd, line, cursor=""):
    original = PROGRAM + " " + line
    send(fd, original + cursor + "\t\x18\x12")
    output = read_until(fd, BUFFER)
    tail = output.split(BUFFER, 1)[1]
    if b"\n" not in tail:
        tail += read_until(fd, b"\n")
    actual = tail.splitlines()[0].decode("utf-8")
    if actual != original:
        raise AssertionError(f"refusal changed {original!r} to {actual!r}")
    # The bound function clears the line after observing it. Execute a harmless
    # command to fence the next prompt rather than relying on redraw output.
    send(fd, "printf '\\nCLI_MOD_RESET\\n'\r")
    output = read_until(fd, b"\r\nCLI_MOD_RESET\r\n")
    if PROMPT not in output.split(b"\r\nCLI_MOD_RESET\r\n", 1)[1]:
        read_until(fd, PROMPT)

def main():
    fish = shutil.which("fish")
    if not fish:
        raise RuntimeError("fish is not installed")
    env = os.environ.copy()
    env.update(
        PATH=str(PROBE.parent) + ":" + env.get("PATH", ""),
        TERM="dumb", LC_ALL="C.UTF-8",
    )
    candidates = [
        ("capt", ["capture\tCapture a region"]),
        ("win f --ag", ["--agent\tAgent name"]),
        ("-s 'socket path' win f --ag", ["--agent\tAgent name"]),
        ("apps Alpha\\ E", ["Alpha Editor\t" + DYNAMIC]),
        ("apps \"Alpha E", ["Alpha Editor\t" + DYNAMIC]),
        ("apps 'Alpha E", ["Alpha Editor\t" + DYNAMIC]),
        ("win f --agent=operator\\ o", ["--agent=operator one\t" + DYNAMIC]),
        ('win f --agent="operator o', ["--agent=operator one\t" + DYNAMIC]),
        ("win f --agent ", ["operator one\t" + DYNAMIC, 'operator\'s "desk"\t' + DYNAMIC]),
        ("apps Alpha", [
            value + "\t" + DYNAMIC for value in (
                "Alpha Editor", 'Alpha\'s "Editor"', "Alpha $(printf inert)",
                "Alpha;*", "Alpha 日本語",
            )
        ]),
        ("apps \"\" Dollar", ["Dollar $(printf SUBSTITUTED)\t" + DYNAMIC]),
        ("apps Unicode\\ 日", ["Unicode 日本語\t" + DYNAMIC]),
        ("apps Space", ["Space trailing \t" + DYNAMIC]),
        ("apps Fish", ["Fish (printf SUBSTITUTED)\t" + DYNAMIC]),
    ]
    for line, expected in candidates:
        actual = query(fish, env, PROGRAM + " " + line)
        if actual != expected:
            raise AssertionError((line, actual, expected))
    # An empty prefix must retain both static and dynamic candidates.
    root = query(fish, env, PROGRAM + " ")
    if "apps\tOpen an application" not in root or "Alpha Editor\t" + DYNAMIC not in root:
        raise AssertionError(root)
    edge = "Testedge-candidate"
    description = "a" * (65536 - len(edge) - 2)
    if query(fish, env, PROGRAM + " apps Testedge") != [edge + "\t" + description]:
        raise AssertionError("exact 64 KiB response did not survive")
    edge_count = query(fish, env, PROGRAM + " apps Testedgecount")
    # Fish omits the empty description separator when displaying candidates.
    if edge_count != [f"Testedgecount-{i}" for i in range(256)]:
        raise AssertionError(f"exact 256-record response changed: {len(edge_count)} rows")
    # Test the adapter's refusal, not Fish's independent variable/file
    # completion facilities. These inputs must have no candidates here.
    rejections = [
        "apps Testfail", "apps Testmalformed", "apps Testpartial",
        "apps Testnul", "apps Testlarge", "apps Testcount", "apps Testcontrol",
        "apps Glob*", "apps $(printf inert)", "apps (printf inert)",
        "apps ; printf inert", "launch -- Dollar",
        "apps \\x44ollar", "apps {Dollar,Fish}",
        "apps a\\",
    ]
    for line in rejections:
        actual = query(fish, env, PROGRAM + " " + line)
        if actual:
            raise AssertionError((line, actual))
    # No completion endpoint for a target in a compound command.
    actual = query(fish, env, "echo inert | " + PROGRAM + " apps Dollar")
    if actual:
        raise AssertionError(actual)
    print(f"Fish native query: {len(candidates)+3}/{len(candidates)+3} candidate cases; "
          f"{len(rejections)+1}/{len(rejections)+1} refusal cases PASS", flush=True)

    init = (
        "set -g fish_greeting ''; set -g fish_autosuggestion_enabled 0; "
        "function fish_prompt; printf 'CLI_MOD_PROMPT> '; end; "
        "function fish_right_prompt; end; "
        "command " + PROGRAM + " fish-script | source; "
        "function _cli_mod_test_buffer; printf '\\nCLI_MOD_BUFFER:%s\\n' "
        '(commandline -b | string collect -a); commandline -r ""; end; '
        r"bind \cx\cr _cli_mod_test_buffer; bind \cb backward-char"
    )
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(fish, [fish, "--no-config", "--private", "-i", "-C", init], env)
    try:
        read_until(fd, PROMPT)
        cases = [
            ("capt", ["capture"]),
            ("capture -42 --format pn", ["capture", "-42", "--format", "png"]),
            ("capture -42 --format=pn", ["capture", "-42", "--format=png"]),
            ("capture -17 --grid 4", ["capture", "-17", "--grid", "42"]),
            ("capture -42 --grid --fo", ["capture", "-42", "--grid", "--format"]),
            ("win f --ag", ["win", "f", "--agent"]),
            ("-s 'socket path' win f --ag", ["-s", "socket path", "win", "f", "--agent"]),
            ('-s "slash\\q" win f --ag', ["-s", "slash\\q", "win", "f", "--agent"]),
            ("apps Alpha\\ E", ["apps", "Alpha Editor"]),
            ('apps "Alpha E', ["apps", "Alpha Editor"]),
            ("apps 'Alpha E", ["apps", "Alpha Editor"]),
            ("apps Alpha\\ Editor Dollar", ["apps", "Alpha Editor", "Dollar $(printf SUBSTITUTED)"]),
            ("apps \"\" Dollar", ["apps", "", "Dollar $(printf SUBSTITUTED)"]),
            ("win f --agent=operator\\ o", ["win", "f", "--agent=operator one"]),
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
            ('apps "Backtick', ["apps", "Backtick \x60printf SUBSTITUTED\x60"]),
            ("apps Bang", ["apps", "Bang!missing"]),
            ('apps "Bang', ["apps", "Bang!missing"]),
            ("apps Quote", ["apps", 'Quote "ending"']),
            ('apps "Quote', ["apps", 'Quote "ending"']),
            ("apps 'Single", ["apps", "Single'ending'"]),
            ("apps Slash", ["apps", "Slash \\path"]),
            ('apps "Slash', ["apps", "Slash \\path"]),
            ("apps Hash", ["apps", "Hash #literal"]),
            ("apps Semi", ["apps", "Semi; printf SUBSTITUTED"]),
            ("apps Glob", ["apps", "Glob *literal?"]),
            ("apps Unicode\\ 日", ["apps", "Unicode 日本語"]),
            ("apps Space", ["apps", "Space trailing "]),
            ("apps -- Dollar", ["apps", "--", "Dollar $(printf SUBSTITUTED)"]),
        ]
        for line, expected in cases:
            inserted(fd, line, expected)
        mid_token = [
            ("apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"], "\x02\x02"),
            ("apps Dollar suffix", ["apps", "Dollar $(printf SUBSTITUTED)", "suffix"], "\x02" * 9),
        ]
        for line, expected, cursor in mid_token:
            inserted(fd, line, expected, cursor)
        refusals = [
            ("apps Testfail", ""),
            ("apps Testmalformed", ""),
            ("apps Testnul", ""),
            ("apps Testlarge", ""),
            ("launch -- Dollar", ""),
        ]
        for line, cursor in refusals:
            refused(fd, line, cursor)
        print(f"Fish PTY: {len(cases)+len(mid_token)}/{len(cases)+len(mid_token)} insertion cases; "
              f"{len(refusals)}/{len(refusals)} refusal cases PASS")
    finally:
        try:
            os.kill(pid, signal.SIGHUP)
        except ProcessLookupError:
            pass
        os.close(fd)
        os.waitpid(pid, 0)

if __name__ == "__main__":
    main()
