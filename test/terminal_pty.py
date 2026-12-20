import os
import sys

if os.name != "posix":
    print("SKIP terminal PTY test: POSIX pseudo-terminals are unavailable on this platform")
    sys.exit(0)

import fcntl
import json
import pty
import select
import struct
import subprocess
import tempfile
import termios
import time
from pathlib import Path

MAX_OUTPUT = 8 * 1024 * 1024
DEADLINE = 20


def main():
    root = Path(__file__).resolve().parent.parent
    master = slave = proc = None
    data = bytearray()
    deadline = time.monotonic() + DEADLINE

    def read_until(token, start=0):
        while True:
            found = data.find(token, start)
            if found != -1:
                return found + len(token)
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise AssertionError("timed out waiting for %r; tail=%r" % (token, bytes(data[-400:])))
            exited = proc.poll() is not None
            wait = 0 if exited else min(remaining, 0.1)
            if select.select([master], [], [], wait)[0]:
                chunk = os.read(master, 4096)
                if chunk:
                    data.extend(chunk)
                    if len(data) > MAX_OUTPUT:
                        raise AssertionError("PTY output exceeded the buffered data cap")
                continue
            if exited:
                raise AssertionError(
                    "child exited (%s) before %r; tail=%r"
                    % (proc.returncode, token, bytes(data[-400:]))
                )

    def press(key, token):
        start = len(data)
        written = os.write(master, key)
        assert written == len(key), "short PTY key write"
        return start, read_until(token, start)

    try:
        master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 32, 120, 0, 0))
        initial = termios.tcgetattr(slave)
        with tempfile.TemporaryDirectory(prefix="rive-terminal-pty-") as temp_dir:
            saved_path = Path(temp_dir) / "trace.json"
            proc = subprocess.Popen(
                ["node", "tools/lab.mjs", "tui", "@gate",
                 "--runtime", "official", "--save", str(saved_path)],
                cwd=str(root), stdin=slave, stdout=slave, stderr=slave,
                close_fds=True, env={**os.environ, "TERM": "xterm-256color"},
            )
            os.set_blocking(master, False)

            ready = read_until(b"RIVE.MBT")
            read_until(b"official", ready)
            read_until(b"progress", ready)
            live = termios.tcgetattr(slave)[3]
            assert (live & (termios.ECHO | termios.ICANON)) == 0, "terminal did not enter raw mode"
            assert data.find(b"\x1b[?1049h") != -1, "alternate screen was not entered"
            assert data.find(b"\x1b[?25l") != -1, "cursor was not hidden"

            press(b" ", b"PAUSED")
            press(b"\x1b[C", b"progress=1")
            press(b"\t", b"submit")
            press(b"\r", b"\x1b[2J")

            start, _ = press(b"b", b"Unable to switch")
            read_until(b"aot", start)
            assert b"official" in data[start:], "failed switch did not keep the old runtime"
            assert proc.poll() is None, "failed switch terminated the terminal"
            press(b"b", b"Switched to moonbit")

            press(b"q", b"\x1b[?1049l")
            code = proc.wait(timeout=max(0.1, deadline - time.monotonic()))
            assert code == 0, "terminal exited with %s" % code

            payload = bytes(data)
            assert payload.rfind(b"\x1b[?1049h") < payload.rfind(b"\x1b[?1049l"), (
                "alternate screen was not restored"
            )
            assert payload.rfind(b"\x1b[?25l") < payload.rfind(b"\x1b[?25h"), (
                "cursor was not restored"
            )
            after = termios.tcgetattr(slave)
            mask = termios.ECHO | termios.ICANON | termios.ISIG
            assert (after[3] & mask) == (initial[3] & mask), "terminal flags were not restored"
            assert (after[3] & termios.ECHO) != 0, "terminal echo was not restored"
            assert after[6][termios.VMIN] == initial[6][termios.VMIN], "VMIN was not restored"
            assert after[6][termios.VTIME] == initial[6][termios.VTIME], "VTIME was not restored"

            saved = json.loads(saved_path.read_text(encoding="utf-8"))
            assert saved.get("version") == 1, "saved trace is not version 1"
            steps = saved.get("steps")
            assert isinstance(steps, list), "saved trace has no step list"
            inputs = [
                (step.get("index"), step.get("value")) for step in steps
                if isinstance(step, dict) and step.get("op") == "input"
            ]
            assert inputs == [(0, 1), (1, 1)], inputs
    finally:
        if proc is not None and proc.poll() is None:
            proc.kill()
            proc.wait()
        for fd in (master, slave):
            if fd is not None:
                os.close(fd)

    print("terminal PTY test passed")


if __name__ == "__main__":
    main()
