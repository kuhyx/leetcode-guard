"""``start_xvfb``: the whole display line is read, and ``:0`` is never handed out."""

from __future__ import annotations

import os
import subprocess
import threading
from unittest.mock import MagicMock, patch

from leetcode_guard.tests._xvfb import start_xvfb


def _servers(*writes: list[bytes]) -> tuple[list[MagicMock], object]:
    """A fake ``Popen`` whose n-th server writes ``writes[n]`` in pieces."""
    made: list[MagicMock] = []

    def popen(_argv: list[str], *, pass_fds: tuple[int], **_kw: object) -> MagicMock:
        fd = os.dup(pass_fds[0])
        pieces = writes[len(made)]

        def write() -> None:
            for piece in pieces:
                os.write(fd, piece)
                threading.Event().wait(0.05)
            os.close(fd)

        threading.Thread(target=write).start()
        made.append(MagicMock())
        return made[-1]

    return made, popen


def test_a_split_line_is_read_whole() -> None:
    """The number and the newline arrive apart, as Xvfb sends them."""
    made, popen = _servers([b"1", b"7", b"\n"])
    with patch.object(subprocess, "Popen", popen):
        server, display = start_xvfb("10x10x8", subprocess.DEVNULL)
    assert (server, display) == (made[0], ":17")
    made[0].terminate.assert_not_called()


def test_display_zero_is_replaced() -> None:
    """``:0`` is held while a second server starts, then stopped."""
    made, popen = _servers([b"0\n"], [b"1\n"])
    with patch.object(subprocess, "Popen", popen):
        server, display = start_xvfb("10x10x8", subprocess.DEVNULL)
    assert (server, display) == (made[1], ":1")
    made[0].terminate.assert_called_once_with()


def test_a_dead_server_reports_no_number() -> None:
    """EOF ends the read; the caller's probe then rejects the display."""
    _made, popen = _servers([])
    with patch.object(subprocess, "Popen", popen):
        assert start_xvfb("10x10x8", subprocess.DEVNULL)[1] == ":"
