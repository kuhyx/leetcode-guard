"""release.sh ships the PC first, then the phone, and stops when the PC fails."""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess

import pytest

_SCRIPT = Path(__file__).resolve().parent.parent / "release.sh"


def _fake(path: Path, code: int) -> None:
    path.write_text(f'#!/bin/sh\necho "{path.name} $*" >>"$CALLS"\nexit {code}\n')
    path.chmod(0o755)


@pytest.mark.parametrize(
    ("deploy_code", "expected"),
    [
        (
            0,
            [
                "deploy.sh --force",
                "store.sh release-all com.kuhy.leetcode_guard --detach",
            ],
        ),
        (1, ["deploy.sh --force"]),
    ],
)
def test_phone_ships_only_after_the_pc(
    tmp_path: Path, deploy_code: int, expected: list[str]
) -> None:
    shutil.copy(_SCRIPT, tmp_path / "release.sh")
    _fake(tmp_path / "deploy.sh", deploy_code)
    _fake(tmp_path / "store.sh", 0)
    calls = tmp_path / "calls"

    done = subprocess.run(
        [str(tmp_path / "release.sh"), "--force"],
        env={
            "PATH": "/usr/bin:/bin",
            "CALLS": str(calls),
            "RELEASE_STORE": str(tmp_path / "store.sh"),
        },
        check=False,
    )

    assert done.returncode == deploy_code
    assert calls.read_text().splitlines() == expected
