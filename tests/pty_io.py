"""Small bounded PTY I/O helpers for native shell qualification."""
import errno
import os
import select
import time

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
