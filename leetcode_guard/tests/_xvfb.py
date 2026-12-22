"""Start a private Xvfb for the real-lock harnesses; never on ``:0``.

``-displayfd`` picks the lowest free number, so with no desktop session
running that is ``:0``, which every lock under test refuses. Xvfb also writes
the number and its newline separately, and dies ("Cannot write display number
to fd") when the reader closes the pipe in between: read the whole line.
"""

from __future__ import annotations

import os
import subprocess
from typing import IO


def _spawn(screen: str, stderr: int | IO[bytes]) -> tuple[subprocess.Popen[bytes], str]:
    """One server and the number it reported (empty if it died first)."""
    read_fd, write_fd = os.pipe()
    server = subprocess.Popen(  # pylint: disable=consider-using-with
        [
            "Xvfb",
            "-displayfd",
            str(write_fd),
            "-screen",
            "0",
            screen,
            "-nolisten",
            "tcp",
        ],
        pass_fds=(write_fd,),
        stdout=subprocess.DEVNULL,
        stderr=stderr,
    )
    os.close(write_fd)
    line = b""
    while not line.endswith(b"\n"):
        chunk = os.read(read_fd, 16)
        if not chunk:
            break
        line += chunk
    os.close(read_fd)
    return server, line.decode().strip()


def start_xvfb(
    screen: str, stderr: int | IO[bytes]
) -> tuple[subprocess.Popen[bytes], str]:
    """A running server and its display, ``:1`` or higher."""
    server, number = _spawn(screen, stderr)
    if number != "0":
        return server, f":{number}"
    try:
        # The first server holds :0 meanwhile, so this one gets another number.
        second, number = _spawn(screen, stderr)
    finally:
        server.terminate()
        server.wait()
    return second, f":{number}"
