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


class Terminal:
    """Bounded PTY session around the interactive Lab view."""

    def __init__(self, root, asset, saved_path=None, extra_args=()):
        self.data = bytearray()
        self.deadline = time.monotonic() + DEADLINE
        self.master, self.slave = pty.openpty()
        fcntl.ioctl(self.slave, termios.TIOCSWINSZ, struct.pack("HHHH", 32, 120, 0, 0))
        self.initial = termios.tcgetattr(self.slave)
        args = ["node", "tools/lab.mjs", "tui", asset, "--runtime", "official"]
        args += list(extra_args)
        if saved_path is not None:
            args += ["--save", str(saved_path)]
        self.proc = subprocess.Popen(
            args,
            cwd=str(root), stdin=self.slave, stdout=self.slave, stderr=self.slave,
            close_fds=True, env={**os.environ, "TERM": "xterm-256color"},
        )
        os.set_blocking(self.master, False)

    def read_until(self, token, start=0):
        while True:
            found = self.data.find(token, start)
            if found != -1:
                return found + len(token)
            remaining = self.deadline - time.monotonic()
            if remaining <= 0:
                raise AssertionError(
                    "timed out waiting for %r; tail=%r" % (token, bytes(self.data[-400:]))
                )
            exited = self.proc.poll() is not None
            wait = 0 if exited else min(remaining, 0.1)
            if select.select([self.master], [], [], wait)[0]:
                chunk = os.read(self.master, 4096)
                if chunk:
                    self.data.extend(chunk)
                    if len(self.data) > MAX_OUTPUT:
                        raise AssertionError("PTY output exceeded the buffered data cap")
                continue
            if exited:
                raise AssertionError(
                    "child exited (%s) before %r; tail=%r"
                    % (self.proc.returncode, token, bytes(self.data[-400:]))
                )

    def press(self, key, token):
        start = len(self.data)
        written = os.write(self.master, key)
        assert written == len(key), "short PTY key write"
        return start, self.read_until(token, start)

    def startup(self, progress=False):
        ready = self.read_until(b"RIVE.MBT")
        self.read_until(b"official", ready)
        if progress:
            self.read_until(b"progress", ready)
        live = termios.tcgetattr(self.slave)[3]
        assert (live & (termios.ECHO | termios.ICANON)) == 0, "terminal did not enter raw mode"
        assert self.data.find(b"\x1b[?1049h") != -1, "alternate screen was not entered"
        assert self.data.find(b"\x1b[?25l") != -1, "cursor was not hidden"

    def quit_and_restore(self):
        self.press(b"q", b"\x1b[?1049l")
        code = self.proc.wait(timeout=max(0.1, self.deadline - time.monotonic()))
        assert code == 0, "terminal exited with %s" % code
        payload = bytes(self.data)
        assert payload.rfind(b"\x1b[?1049h") < payload.rfind(b"\x1b[?1049l"), (
            "alternate screen was not restored"
        )
        assert payload.rfind(b"\x1b[?25l") < payload.rfind(b"\x1b[?25h"), (
            "cursor was not restored"
        )
        after = termios.tcgetattr(self.slave)
        mask = termios.ECHO | termios.ICANON | termios.ISIG
        assert (after[3] & mask) == (self.initial[3] & mask), "terminal flags were not restored"
        assert (after[3] & termios.ECHO) != 0, "terminal echo was not restored"
        assert after[6][termios.VMIN] == self.initial[6][termios.VMIN], "VMIN was not restored"
        assert after[6][termios.VTIME] == self.initial[6][termios.VTIME], "VTIME was not restored"

    def close(self):
        if self.proc is not None and self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()
        for fd in (self.master, self.slave):
            if fd is not None:
                os.close(fd)


def main():
    root = Path(__file__).resolve().parent.parent
    with tempfile.TemporaryDirectory(prefix="rive-terminal-pty-") as temp_dir:
        saved_path = Path(temp_dir) / "trace.json"
        gate = None
        pulse = None
        clipped = None
        try:
            gate = Terminal(root, "@gate", saved_path)
            gate.startup(progress=True)
            gate.press(b" ", b"PAUSED")
            gate.press(b"\x1b[C", b"progress=1")
            gate.press(b"\t", b"submit")
            gate.press(b"\r", b"\x1b[2J")
            start, _ = gate.press(b"b", b"Switched to aot")
            assert b"aot" in gate.data[start:], "gate did not switch to AOT"
            assert gate.proc.poll() is None, "supported switch terminated the terminal"
            gate.quit_and_restore()

            saved = json.loads(saved_path.read_text(encoding="utf-8"))
            assert saved.get("version") == 1, "saved trace is not version 1"
            steps = saved.get("steps")
            assert isinstance(steps, list), "saved trace has no step list"
            inputs = [
                (step.get("index"), step.get("value")) for step in steps
                if isinstance(step, dict) and step.get("op") == "input"
            ]
            assert inputs == [(0, 1), (1, 1)], inputs

            pulse = Terminal(root, "@pulse")
            pulse.startup()
            pulse.press(b" ", b"PAUSED")
            start, _ = pulse.press(b"b", b"Switched to aot")
            assert b"aot" in pulse.data[start:], "pulse did not switch to AOT"
            assert pulse.proc.poll() is None, "supported switch terminated the terminal"
            pulse.quit_and_restore()

            clipped = Terminal(root, "@pulse", extra_args=["--clip", "0"])
            clipped.startup()
            clipped.press(b" ", b"PAUSED")
            start, _ = clipped.press(b"b", b"Unable to switch")
            clipped.read_until(b"aot", start)
            assert b"official" in clipped.data[start:], "failed switch did not keep the old runtime"
            assert clipped.proc.poll() is None, "failed switch terminated the terminal"
            clipped.press(b"b", b"Switched to moonbit")
            clipped.quit_and_restore()
        finally:
            if gate is not None:
                gate.close()
            if pulse is not None:
                pulse.close()
            if clipped is not None:
                clipped.close()

    print("terminal PTY test passed")


if __name__ == "__main__":
    main()
