"""What the two halves of ``dart_parity_net2.py`` share."""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from pathlib import Path


class Lines(logging.Handler):
    """Collects what a module logs."""

    def __init__(self, name: str) -> None:
        super().__init__()
        self.lines: list[str] = []
        logger = logging.getLogger(name)
        logger.addHandler(self)
        logger.propagate = False

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(record.getMessage())


def put(path: Path, text: str | None) -> None:
    path.unlink(missing_ok=True)
    if text is not None:
        path.write_text(text, encoding="utf-8")


def text_of(path: Path) -> str | None:
    return path.read_text(encoding="utf-8") if path.exists() else None
