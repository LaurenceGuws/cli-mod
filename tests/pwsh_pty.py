"""Qualify generated PowerShell completion through native TabExpansion2 and PSReadLine."""
import base64
import fcntl
from functools import partial
import json
import os
import pathlib
import pty
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios

from pty_io import read_until as pty_read_until, send

PROBE = pathlib.Path(sys.argv[1]).resolve()
PROGRAM = PROBE.name
PROMPT = b"CLI_MOD_PROMPT> "
MARKER = b"CLI_MOD_ARGV:"
BUFFER = b"CLI_MOD_BUFFER:"
DYNAMIC = "Synthetic dynamic candidate"
read_until = partial(pty_read_until, seconds=8, reply_cursor=True)

def literal(value):
    if re.fullmatch(r"[A-Za-z0-9_-]+", value):
        return value
    return "'" + re.sub(r"['\u2018\u2019\u201a\u201b]", lambda m: m[0] * 2, value) + "'"

def candidate(value, description=DYNAMIC):
    return {"text": literal(value), "display": value, "tooltip": description or value, "type": 8}

def run(pwsh, env, code):
    encoded = base64.b64encode(code.encode("utf-16le")).decode("ascii")
    result = subprocess.run(
        [pwsh, "-NoLogo", "-NoProfile", "-NonInteractive", "-EncodedCommand", encoded],
        env=env, capture_output=True, text=True, timeout=20,
    )
    if result.returncode or result.stderr:
        raise AssertionError((result.returncode, result.stdout[-1000:], result.stderr[-2000:]))
    return result.stdout

def line_receipt(fd, marker):
    output = read_until(fd, marker)
    tail = output.split(marker, 1)[1]
    if b"\n" not in tail:
        tail += read_until(fd, b"\n")
    return tail.splitlines()[0].decode("utf-8")

def inserted(fd, line, expected, cursor="", prefix=""):
    send(fd, prefix + PROGRAM + " " + line + cursor + "\t\x07")
    # A private bound widget observes the actual editor buffer after Tab.
    # This synchronizes on PSReadLine, not a sleep or incremental repaint.
    line_receipt(fd, BUFFER)
    send(fd, "\r")
    output = read_until(fd, MARKER)
    tail = output.split(MARKER, 1)[1]
    if PROMPT not in tail:
        tail += read_until(fd, PROMPT)
    actual = json.loads(tail.splitlines()[0])
    if actual != expected:
        raise AssertionError((line, actual, expected, output[-1000:]))

def refused(fd, line, cursor=""):
    original = PROGRAM + " " + line
    send(fd, original + cursor + "\t\x07")
    actual = line_receipt(fd, BUFFER)
    if actual != original:
        raise AssertionError((line, actual, original))
    # Only the benign synthetic lines below are executed after refusal.
    send(fd, "\r")
    output = read_until(fd, MARKER)
    tail = output.split(MARKER, 1)[1]
    if PROMPT not in tail:
        tail += read_until(fd, PROMPT)
    if json.loads(tail.splitlines()[0]) != line.split():
        raise AssertionError((line, tail))

def main():
    pwsh = shutil.which("pwsh")
    if not pwsh:
        raise RuntimeError("PowerShell is not installed")
    env = os.environ.copy()
    env.update(PATH=str(PROBE.parent) + ":" + env.get("PATH", ""),
               TERM="xterm-256color", LC_ALL="C.UTF-8", POWERSHELL_TELEMETRY_OPTOUT="1")
    with tempfile.TemporaryDirectory(prefix="pwsh-test-", dir=".zig-cache") as temporary:
        directory = pathlib.Path(temporary).resolve()
        for name in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
            env[name] = str(directory / name)
        script = directory / "completion.ps1"
        script.write_bytes(subprocess.check_output([str(PROBE), "pwsh-script"], env=env, timeout=5))
        work = directory / "provider working directory"
        work.mkdir()
        source = ". " + literal(str(script))
        cases = [
            ("capt", [candidate("capture", "Capture a region")]),
            ("win f --ag", [candidate("--agent", "Agent name")]),
            ('-s "socket path" win f --ag', [candidate("--agent", "Agent name")]),
            ('apps "Alpha E', [candidate("Alpha Editor")]),
            ("apps 'Alpha E", [candidate("Alpha Editor")]),
            ('win f --agent="operator o', [candidate("--agent=operator one")]),
            ("win f --agent='operator o", [candidate("--agent=operator one")]),
            ("win f --agent ", [candidate("operator one"), candidate('operator\'s "desk"')]),
            ("apps Alpha", [candidate(v) for v in (
                "Alpha Editor", 'Alpha\'s "Editor"', "Alpha $(printf inert)", "Alpha;*", "Alpha 日本語")]),
            ('apps "" Dollar', [candidate("Dollar $(printf SUBSTITUTED)")]),
            ('apps "Unicode 日', [candidate("Unicode 日本語")]),
            ("apps Space", [candidate("Space trailing ")]),
            ("apps Fish", [candidate("Fish (printf SUBSTITUTED)")]),
            ("apps Testedge", [candidate("Testedge-candidate", "a" * (65536 - len("Testedge-candidate") - 2))]),
            ("apps Testedgecount", [candidate(f"Testedgecount-{i}", "") for i in range(256)]),
            ("apps Teststderr", [candidate("Teststderr-candidate", "Drained stderr")]),
            ("apps Testcwd", [candidate("Testcwd-candidate", str(work))]),
            ("apps Testsmart", [candidate("Testsmart ’quote‘", "Smart quotes")]),
            ("apps Teststop", [candidate("Teststop-candidate", "Ordinary candidate")]),
            ("apps -- Dollar", [candidate("Dollar $(printf SUBSTITUTED)")]),
        ]
        refusals = [
            "apps Testfail", "apps Testmalformed", "apps Testpartial", "apps Testnul",
            "apps Testbadutf8", "apps Testlarge", "apps Testcount", "apps Testcontrol",
            "apps Glob* Dollar", 'apps "$HOME" Dollar', "apps $HOME Dollar",
            "apps (Write-Output inert) Dollar", "apps ~ Dollar", "apps --% Dollar",
            "apps -s:op Dollar", "apps foo,bar Dollar", "launch -- Dollar",
            "apps Teststall",
        ]
        requests = []
        expected = []
        for line, matches in cases + [(line, []) for line in refusals]:
            full = PROGRAM + " " + line
            requests.append({"line": full, "cursor": len(full), "legacy": False})
            expected.append(matches)
        # The native AST knows the full word's end offset even at an earlier cursor.
        full = PROGRAM + " apps Dollar"
        requests.extend([
            {"line": full + " suffix", "cursor": len(full), "legacy": False},
            {"line": full + "ZZ", "cursor": len(full), "legacy": False},
            {"line": full, "cursor": len(full), "legacy": True},
        ])
        expected.extend([[candidate("Dollar $(printf SUBSTITUTED)")], [], []])
        data = directory / "requests.json"
        data.write_text(json.dumps(requests, ensure_ascii=False), encoding="utf-8")
        code = (
            "$ErrorActionPreference='Stop'; " + source +
            "; Set-Location -LiteralPath " + literal(str(work)) +
            "; $cases=Get-Content -Raw -LiteralPath " + literal(str(data)) + " | ConvertFrom-Json\n" +
            r"""
foreach($case in $cases) {
    $PSNativeCommandArgumentPassing = if ($case.legacy) { 'Legacy' } else { 'Standard' }
    $watch=[System.Diagnostics.Stopwatch]::StartNew()
    $r=TabExpansion2 $case.line $case.cursor
    $watch.Stop()
    $matches=@(foreach($m in $r.CompletionMatches) {
        @{text=$m.CompletionText;display=$m.ListItemText;tooltip=$m.ToolTip;type=[int]$m.ResultType}
    })
    [Console]::WriteLine((@{matches=$matches;start=$r.ReplacementIndex;length=$r.ReplacementLength;ms=$watch.ElapsedMilliseconds} | ConvertTo-Json -Depth 5 -Compress))
}
"""
        )
        results = [json.loads(line) for line in run(pwsh, env, code).splitlines()]
        if len(results) != len(expected):
            raise AssertionError(("result count", len(results), len(expected)))
        for request, result, matches in zip(requests, results, expected):
            if result["matches"] != matches:
                raise AssertionError((request, repr(result["matches"])[:1000], repr(matches)[:1000]))
            if request["line"].endswith(" Teststall"):
                if not 2500 <= result["ms"] < 6000:
                    raise AssertionError(("provider timeout", result["ms"]))
        # The timed-out synthetic provider must not remain alive.
        for entry in pathlib.Path("/proc").iterdir():
            if not entry.name.isdecimal():
                continue
            try:
                argv = (entry / "cmdline").read_bytes().split(b"\0")
            except (FileNotFoundError, PermissionError, ProcessLookupError):
                continue
            if argv[:1] == [os.fsencode(PROBE)] and argv[-2:] == [b"Teststall", b""]:
                raise AssertionError("stalled synthetic provider survived cancellation")
        # Explicitly verify the native insertion span ends before the later argument.
        earlier = results[-3]
        if earlier["start"] != len(PROGRAM + " apps ") or earlier["length"] != len("Dollar"):
            raise AssertionError(earlier)
        print(f"PowerShell native query: {len(cases)+1}/{len(cases)+1} candidate cases; "
              f"{len(refusals)+2}/{len(refusals)+2} refusal cases PASS", flush=True)

        init = (
            source + "; Import-Module PSReadLine; $PSNativeCommandArgumentPassing='Standard'; "
            "Set-PSReadLineOption -HistorySaveStyle SaveNothing -PredictionSource None -EditMode Emacs -BellStyle None -HistorySavePath " +
            literal(str(directory / "history")) + "; Set-PSReadLineKeyHandler -Key Tab -Function Complete; "
            "Set-PSReadLineKeyHandler -Chord Ctrl+g -ScriptBlock { $line=''; $cursor=0; "
            "[Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line,[ref]$cursor); "
            "[Console]::WriteLine(); [Console]::WriteLine('CLI_MOD_BUFFER:' + $line) }; "
            "function prompt { 'CLI_MOD_PROMPT> ' }"
        )
        pid, fd = pty.fork()
        if pid == 0:
            os.execve(pwsh, [pwsh, "-NoLogo", "-NoProfile", "-NoExit", "-Command", init], env)
        try:
            fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 28, 160, 0, 0))
            read_until(fd, PROMPT)
            insertions = [
                ("capt", ["capture"]),
                ("capture -42 --format pn", ["capture", "-42", "--format", "png"]),
                ("capture -42 --format=pn", ["capture", "-42", "--format=png"]),
                ("capture -17 --grid 4", ["capture", "-17", "--grid", "42"]),
                ("capture -42 --grid --fo", ["capture", "-42", "--grid", "--format"]),
                ("win f --ag", ["win", "f", "--agent"]),
                ('-s "socket path" win f --ag', ["-s", "socket path", "win", "f", "--agent"]),
                ('apps "Alpha E', ["apps", "Alpha Editor"]),
                ("apps 'Alpha E", ["apps", "Alpha Editor"]),
                ('apps "" Dollar', ["apps", "", "Dollar $(printf SUBSTITUTED)"]),
                ('win f --agent="operator o', ["win", "f", "--agent=operator one"]),
                ("win f --agent='operator o", ["win", "f", "--agent=operator one"]),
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
                ("apps Testsmart", ["apps", "Testsmart ’quote‘"]),
            ]
            for line, argv in insertions:
                inserted(fd, line, argv)
            inserted(fd, "apps Dollar suffix", ["apps", "Dollar $(printf SUBSTITUTED)", "suffix"], "\x02"*7)
            inserted(fd, "apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"], prefix="Write-Output inert | ")
            for line, cursor in [("apps Testfail", ""), ("apps Testnul", ""), ("apps DollarZZ", "\x02"*2), ("launch -- Dollar", "")]:
                refused(fd, line, cursor)
            print(f"PSReadLine: {len(insertions)+2}/{len(insertions)+2} insertion cases; 4/4 refusal cases PASS")
        finally:
            try:
                os.kill(pid, signal.SIGHUP)
            except ProcessLookupError:
                pass
            os.close(fd)
            os.waitpid(pid, 0)

if __name__ == "__main__":
    main()
