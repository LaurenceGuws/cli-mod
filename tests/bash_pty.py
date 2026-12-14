"""Exercise real Readline insertion in a private PTY without user startup files."""
import errno
import json
import os
import pathlib
import pty
import select
import shutil
import signal
import sys
import time

PROBE = pathlib.Path(sys.argv[1]).resolve()
PROGRAM = PROBE.name
PROMPT = b"CLI_MOD_PROMPT> "
MARKER = b"CLI_MOD_ARGV:"
BUFFER = b"CLI_MOD_BUFFER:"

def read_until(fd, marker, seconds=5):
    deadline = time.monotonic() + seconds
    data = bytearray()
    while marker not in data:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise AssertionError(f"PTY timeout waiting for {marker!r}: {bytes(data)!r}")
        try:
            chunk = os.read(fd, 65536)
        except OSError as exc:
            if exc.errno != errno.EIO:
                raise
            raise AssertionError(f"PTY closed: {bytes(data)!r}") from exc
        if not chunk:
            raise AssertionError(f"PTY EOF: {bytes(data)!r}")
        data.extend(chunk)
    return bytes(data)

def send(fd, text):
    os.write(fd, text.encode("utf-8"))

def inserted(fd, line, expected):
    send(fd, PROGRAM + " " + line + "\t\n")
    output = read_until(fd, PROMPT)
    if MARKER not in output:
        raise AssertionError(f"{line!r}: no argv receipt: {output!r}")
    raw = output.split(MARKER, 1)[1].splitlines()[0]
    actual = json.loads(raw)
    if actual != expected:
        raise AssertionError(f"{line!r}: {actual!r} != {expected!r}; {output!r}")

def refused(fd, line, cursor=""):
    original = PROGRAM + " " + line
    send(fd, original + cursor + "\t\x18\x12")
    output = read_until(fd, BUFFER)
    # The marker and its contents may arrive in different PTY reads.
    if b"\n" not in output.split(BUFFER, 1)[1]:
        output += read_until(fd, b"\n")
    actual = output.split(BUFFER, 1)[1].splitlines()[0].decode("utf-8")
    if actual != original:
        raise AssertionError(f"refusal changed {original!r} to {actual!r}")
    # Clear the entire unexecuted line and use an actual command receipt as
    # the reset fence; a Readline redraw is not a new prompt.
    send(fd, "\x01\x0bprintf '\\nCLI_MOD_RESET\\n'\n")
    read_until(fd, b"\r\nCLI_MOD_RESET\r\n" + PROMPT)

def main():
    bash = shutil.which("bash")
    if not bash:
        raise RuntimeError("bash is not installed")
    env = os.environ.copy()
    for name in ("ENV", "BASH_ENV", "PROMPT_COMMAND", "BASHOPTS", "SHELLOPTS"):
        env.pop(name, None)
    env.update(
        PATH=str(PROBE.parent) + ":" + env.get("PATH", ""),
        PS1=PROMPT.decode(), PS2="CLI_MOD_MORE> ",
        TERM="xterm", INPUTRC="/dev/null", HISTFILE="/dev/null",
        LC_ALL="C.UTF-8",
    )
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(bash, [bash, "--noprofile", "--norc", "-i"], env)
    try:
        read_until(fd, PROMPT)
        setup = (
            "set -H; bind 'set enable-bracketed-paste off'; "
            "bind 'set bell-style none'; "
            "bind 'set editing-mode emacs'; "
            "bind 'set completion-ignore-case off'; "
            "source <(command " + PROGRAM + " bash-script); "
            "_cli_mod_test_buffer() { printf '\\nCLI_MOD_BUFFER:%s\\n' \"$READLINE_LINE\"; }; "
            "bind -x '\"\\C-x\\C-r\":_cli_mod_test_buffer'; "
            "complete -p " + PROGRAM
        )
        send(fd, setup + "\n")
        registration = read_until(fd, PROMPT)
        if b"complete -o noquote -o nosort -F _cli_mod_complete_v1 " not in registration:
            raise AssertionError(f"registration unavailable: {registration!r}")
        cases = [
            ("capt", ["capture"]),
            ("win f --ag", ["win", "f", "--agent"]),
            ("-s 'socket path' win f --ag", ["-s", "socket path", "win", "f", "--agent"]),
            ('-s "slash\\q" win f --ag', ["-s", "slash\\q", "win", "f", "--agent"]),
            ("apps Alpha\\ E", ["apps", "Alpha Editor"]),
            ("apps \"Alpha E", ["apps", "Alpha Editor"]),
            ("apps 'Alpha E", ["apps", "Alpha Editor"]),
            ("apps Alpha\\ Editor Dollar", ["apps", "Alpha Editor", "Dollar $(printf SUBSTITUTED)"]),
            ("win f --agent=operator\\ o", ["win", "f", "--agent=operator one"]),
            ('win f --agent="operator o', ["win", "f", "--agent=operator one"]),
            ("win f --agent='operator o", ["win", "f", "--agent=operator one"]),
            ("apps Colon:v", ["apps", "Colon:value"]),
            ("apps Equals=v", ["apps", "Equals=value"]),
            ("apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"]),
            ('apps "Dollar', ["apps", "Dollar $(printf SUBSTITUTED)"]),
            ("apps 'Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"]),
            ("apps Backtick", ["apps", "Backtick `printf SUBSTITUTED`"]),
            ('apps "Backtick', ["apps", "Backtick `printf SUBSTITUTED`"]),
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
        rejections = [
            ("apps Testfail", ""),
            ("apps Testmalformed", ""),
            ("apps Testpartial", ""),
            ("apps Testnul", ""),
            ("apps Testlarge", ""),
            ("apps Testcount", ""),
            ("apps Dollar", "\x02\x02"),
            ("apps $(printf inert)", ""),
            ("apps $HOME", ""),
            ("apps Glob*", ""),
            ("apps ; printf inert", ""),
            ("launch -- Dollar", ""),
        ]
        for line, cursor in rejections:
            refused(fd, line, cursor)
        print(f"Bash Readline: {len(cases)}/{len(cases)} insertion cases; "
              f"{len(rejections)}/{len(rejections)} refusal cases PASS")
    finally:
        try:
            os.kill(pid, signal.SIGHUP)
        except ProcessLookupError:
            pass
        os.close(fd)
        os.waitpid(pid, 0)

if __name__ == "__main__":
    main()
