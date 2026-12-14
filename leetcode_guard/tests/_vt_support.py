"""Helpers for ``test_vt_guard``: the setxkbmap calls and a blocking stand-in."""

from __future__ import annotations

import subprocess
import threading
from unittest.mock import MagicMock

_SETXKBMAP = "/usr/bin/setxkbmap"
_DISABLE = [_SETXKBMAP, "-option", "srvrkeys:none"]
_RESTORE = [_SETXKBMAP, "-option", ""]
_QUERY = [_SETXKBMAP, "-query"]
_OFF = "layout:     pl\noptions:    grp:alt_shift_toggle,srvrkeys:none\n"
_ON = "layout:     pl\n"
_WAIT = 5.0


class _SlowSetxkbmap:
    """A ``subprocess.run`` stand-in that blocks until the test lets it go."""

    def __init__(self) -> None:
        self.started = threading.Event()
        self.release = threading.Event()
        self.calls: list[list[str]] = []

    def __call__(self, cmd: list[str], **_kwargs: object) -> None:
        self.calls.append(cmd)
        self.started.set()
        self.release.wait(_WAIT)


def _join_worker() -> None:
    for thread in threading.enumerate():
        if thread.name == "vt-reassert":
            thread.join(_WAIT)


def _keymap(options: str) -> MagicMock:
    """A ``subprocess.run`` stand-in whose ``-query`` prints ``options``."""

    def fake(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
        out = options if cmd == _QUERY else ""
        return subprocess.CompletedProcess(cmd, 0, stdout=out, stderr="")

    return MagicMock(side_effect=fake)


def _calls(mock: MagicMock) -> list[list[str]]:
    return [call.args[0] for call in mock.call_args_list]
