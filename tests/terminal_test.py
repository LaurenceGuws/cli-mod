"""Verify actual stream detection and literal output through pipes and a private PTY."""
if not __debug__:
    raise SystemExit("This test requires Python assertions; disable optimization")

import errno
import os
import pathlib
import pty
import re
import subprocess
import sys
import termios

PROBE = str(pathlib.Path(sys.argv[1]).resolve())
PLAIN = (
    "Job     State      PID\n"
    "home    ready    12345\n"
    "日本語  idle         7\n"
    "é       stopped     42\n"
    "\n"
    "Node:     home\n"
    "Status:   ready\n"
    "Message:  hello\\x1b[2J\\n\n"
    "\n"
    "Fleet\n"
    "├── home\n"
    "│   ├── wayspot\n"
    "│   └── snowman\n"
    "└── kitten\n"
).encode("utf-8")
SGR = re.compile(rb"\x1b\[(?:0|1|2|31|32|36)m")


def environment(term="xterm-256color", no_color=None):
    env = os.environ.copy()
    env.pop("NO_COLOR", None)
    env.pop("TERM", None)
    if term is not None:
        env["TERM"] = term
    if no_color is not None:
        env["NO_COLOR"] = no_color
    return env


def redirected(env):
    result = subprocess.run([PROBE], env=env, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=5, check=True)
    assert not result.stderr, result.stderr
    return result.stdout


def terminal(env):
    master, slave = pty.openpty()
    try:
        # Retain actual terminal detection, but avoid LF->CRLF translation.
        attrs = termios.tcgetattr(slave)
        attrs[1] &= ~termios.OPOST
        termios.tcsetattr(slave, termios.TCSANOW, attrs)
        result = subprocess.run([PROBE], env=env, stdin=subprocess.DEVNULL,
                                stdout=slave, stderr=subprocess.PIPE, timeout=5, check=True)
        assert not result.stderr, result.stderr
        os.close(slave)
        slave = None
        data = bytearray()
        while True:
            try:
                chunk = os.read(master, 4096)
            except OSError as exc:
                if exc.errno != errno.EIO:
                    raise
                break
            if not chunk:
                break
            data.extend(chunk)
            assert len(data) <= 65536, "unexpected terminal output volume"
        return bytes(data)
    finally:
        if slave is not None:
            os.close(slave)
        os.close(master)


for env in (environment(), environment(no_color="1"), environment(term=None)):
    actual = redirected(env)
    assert actual == PLAIN, (actual, PLAIN)
colored = terminal(environment())
assert b"\x1b[32mready\x1b[0m" in colored
assert b"\x1b[31mstopped\x1b[0m" in colored
assert SGR.sub(b"", colored) == PLAIN, colored
assert b"\x1b[2J" not in colored
assert terminal(environment(no_color="")) == colored
for env in (environment(no_color="1"), environment(term="dumb"), environment(term=None)):
    actual = terminal(env)
    assert actual == PLAIN, (actual, PLAIN)
print("Terminal streams: 8/8 PASS (3 redirected, 5 real PTY)")
print(PLAIN.decode("utf-8"), end="")
