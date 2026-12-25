"""A test's git commands never reach the clone that runs the tests."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import sys

GIT = shutil.which("git") or "/usr/bin/git"
HERE = Path(__file__).resolve().parent

INNER = """
import subprocess
def test_init(tmp_path):
    subprocess.run([{git!r}, "-C", str(tmp_path), "init", "-q"], check=True)
    subprocess.run(
        [{git!r}, "-C", str(tmp_path), "config", "user.name", "t"], check=True
    )
"""


def test_a_hooks_git_dir_does_not_reach_the_tests(tmp_path: Path) -> None:
    """A run started with ``GIT_DIR`` set, as by a push, leaves that clone alone."""
    clone = tmp_path / "clone"
    subprocess.run([GIT, "init", "-q", str(clone)], check=True)
    config = clone / ".git" / "config"
    before = config.read_text(encoding="utf-8")
    suite = tmp_path / "suite"
    suite.mkdir()
    shutil.copy(HERE / "conftest.py", suite / "conftest.py")
    (suite / "test_inner.py").write_text(INNER.format(git=GIT), encoding="utf-8")
    env = {**os.environ, "GIT_DIR": str(clone / ".git")}
    done = subprocess.run(
        [sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", str(suite)],
        cwd=suite,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert done.returncode == 0, done.stdout + done.stderr
    assert config.read_text(encoding="utf-8") == before
