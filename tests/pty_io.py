"""Small bounded PTY I/O helpers for native shell qualification."""
import errno
import os
import re
import select
import time

def read_until(fd, marker, seconds=5, *, reply_cursor=False, match_redraw=False):
    deadline = time.monotonic() + seconds
    data = bytearray()
    scan = 0
    while marker not in data:
        # Reedline can repaint just the suffix, with cursor controls between fragments.
        if match_redraw and marker in re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]", b"", data):
            break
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
        if len(data) > 1024 * 1024:
            raise AssertionError("PTY output exceeded test budget")
        if reply_cursor:
            while (index := data.find(b"\x1b[6n", scan)) >= 0:
                os.write(fd, b"\x1b[1;1R")
                scan = index + 4
    return bytes(data)

def send(fd, text):
    os.write(fd, text.encode("utf-8"))
