"""Exercise native compinit/compadd, descriptions and literal ZLE insertion."""
import fcntl
import json
import os
import pathlib
import pty
import shutil
import signal
import struct
import sys
import termios

from pty_io import read_until, send

PROBE = pathlib.Path(sys.argv[1]).resolve()
PROGRAM = PROBE.name
PROMPT = b"CLI_MOD_PROMPT> "
MARKER = b"CLI_MOD_ARGV:"
BUFFER = b"CLI_MOD_BUFFER:"
MATCHES = b"CLI_MOD_MATCHES:"

def through_line(fd, marker):
    output = read_until(fd, marker)
    tail = output.split(marker, 1)[1]
    if b"\n" not in tail:
        output += read_until(fd, b"\n")
        tail = output.split(marker, 1)[1]
    return output, tail.splitlines()[0]

def inserted(fd, line, expected, cursor="", prefix=""):
    send(fd, prefix + PROGRAM + " " + line + cursor + "\t\r")
    output = read_until(fd, MARKER)
    tail = output.split(MARKER, 1)[1]
    if PROMPT not in tail:
        tail += read_until(fd, PROMPT)
    actual = json.loads(tail.splitlines()[0])
    if actual != expected:
        raise AssertionError(f"{line!r}: {actual!r} != {expected!r}; {output!r}")

def inspect(fd, line, count, success, cursor="", key="\t", expect_unchanged=False):
    original = PROGRAM + " " + line
    send(fd, original + cursor + key)
    match_output, receipt = through_line(fd, MATCHES)
    expected = f"{count}:{0 if success else 1}".encode()
    if receipt != expected:
        raise AssertionError((line, receipt, expected, match_output))
    send(fd, "\x18\x12")
    buffer_output, raw = through_line(fd, BUFFER)
    actual = raw.decode("utf-8")
    if expect_unchanged and actual != original:
        raise AssertionError(f"refusal changed {original!r} to {actual!r}")
    # The observation widget clears the line. Fence the next operation with
    # a real command receipt, not a redraw that looks like a prompt.
    send(fd, "printf '\\nCLI_MOD_RESET\\n'\r")
    reset = read_until(fd, b"\r\nCLI_MOD_RESET\r\n")
    if PROMPT not in reset.split(b"\r\nCLI_MOD_RESET\r\n", 1)[1]:
        read_until(fd, PROMPT)
    return match_output + buffer_output

def main():
    zsh = shutil.which("zsh")
    if not zsh:
        raise RuntimeError("zsh is not installed")
    env = os.environ.copy()
    env.update(
        PATH=str(PROBE.parent) + ":" + env.get("PATH", ""),
        PS1=PROMPT.decode(), PS2="CLI_MOD_MORE> ",
        TERM="xterm", LC_ALL="C.UTF-8", HISTFILE="/dev/null",
    )
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(zsh, [zsh, "-f", "-i"], env)
    try:
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 28, 120, 0, 0))
        read_until(fd, PROMPT)
        setup = (
            "autoload -Uz compinit; compinit -D -i; bindkey -e; "
            "setopt BANG_HIST; unsetopt PROMPT_SP AUTO_LIST; SAVEHIST=0; "
            "source <(command " + PROGRAM + " zsh-script); "
            "print -r -- \"REGISTERED:$_comps[" + PROGRAM + "]\""
        )
        send(fd, setup + "\r")
        registration = read_until(fd, PROMPT)
        if ("REGISTERED:_cli_mod_zsh_complete_v1 " + PROGRAM).encode() not in registration:
            raise AssertionError(f"registration unavailable: {registration!r}")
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
            ('apps "" Dollar', ["apps", "", "Dollar $(printf SUBSTITUTED)"]),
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
        mid = [
            ("apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"], "\x02" * 2),
            ("apps Dollar suffix", ["apps", "Dollar $(printf SUBSTITUTED)", "suffix"], "\x02" * 9),
        ]
        for line, expected, cursor in mid:
            inserted(fd, line, expected, cursor)
        # Native compinit owns the current command segment, even in a pipe.
        inserted(fd, "apps Dollar", ["apps", "Dollar $(printf SUBSTITUTED)"], prefix="printf inert | ")
        print(f"Zsh ZLE: {len(cases)+len(mid)+1}/{len(cases)+len(mid)+1} insertion cases PASS", flush=True)

        # Observe the real compadd result and pager without replacing its
        # insertion machinery. This test-only wrapper calls the actual adapter.
        instrument = (
            "functions -c _cli_mod_zsh_complete_v1 _cli_mod_test_original; "
            '_cli_mod_zsh_complete_v1() { _cli_mod_test_original "$@"; local rc=$?; '
            'print -ru2 -- "CLI_MOD_MATCHES:$compstate[nmatches]:$rc"; return $rc; }; '
            '_cli_mod_test_buffer() { zle -I; print -r -- "CLI_MOD_BUFFER:$BUFFER"; '
            "BUFFER=''; CURSOR=0; zle -R; }; "
            "zle -N _cli_mod_test_buffer; bindkey '^X^R' _cli_mod_test_buffer; bindkey '^D' list-choices"
        )
        send(fd, instrument + "\r")
        read_until(fd, PROMPT)
        for line, count in [("apps Testedge", 1), ("apps Testedgecount", 256), ("win ", 7)]:
            inspect(fd, line, count, True)
        pager = inspect(fd, "apps Alpha", 5, True, key="\x04", expect_unchanged=True)
        for value in ("Alpha Editor", 'Alpha\'s "Editor"', "Alpha $(printf inert)", "Alpha;*", "Alpha 日本語"):
            display = (value + " -- Synthetic dynamic candidate").encode()
            if display not in pager:
                raise AssertionError(f"description missing: {display!r}")
        refusals = [
            "apps Testfail", "apps Testmalformed", "apps Testpartial", "apps Testnul",
            "apps Testlarge", "apps Testcount", "apps Testcontrol",
            "apps Glob* Dollar", 'apps "$HOME" Dollar',
            "apps =printf Dollar", "apps {Dollar,Fish} Dollar",
            "apps a\\", "launch -- Dollar",
        ]
        for line in refusals:
            inspect(fd, line, 0, False, expect_unchanged=True)
        send(fd, "setopt COMPLETE_IN_WORD\r")
        read_until(fd, PROMPT)
        inspect(fd, "apps Dollar", 0, False, cursor="\x02"*2, expect_unchanged=True)
        print(f"Zsh native matches: 4/4 candidate/pager cases; "
              f"{len(refusals)+1}/{len(refusals)+1} refusal cases PASS")
    finally:
        try:
            os.kill(pid, signal.SIGHUP)
        except ProcessLookupError:
            pass
        os.close(fd)
        os.waitpid(pid, 0)

if __name__ == "__main__":
    main()
