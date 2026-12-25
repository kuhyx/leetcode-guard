"""A stand-in for the built Dart guard, for the tests of the shell scripts."""

from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from pathlib import Path

LIVE = ".local/lib/leetcode-guard/current/bin/leetcode-guard"
COACH = ".local/lib/leetcode-guard/current/bin/leetcode-coach"
_GUARD = (
    '#!/bin/bash\necho "guard $*" >> "${PY_LOG:-/dev/null}"\nexit "${GUARD_EXIT:-0}"\n'
)


def fake_guard(home: Path) -> Path:
    """Put a guard that logs its arguments where the units look for it."""
    guard = home / LIVE
    guard.parent.mkdir(parents=True, exist_ok=True)
    guard.write_text(_GUARD, encoding="utf-8")
    guard.chmod(0o755)
    return guard


def fake_coach(home: Path) -> Path:
    """Put a coach program that answers 0 where the links and the unit look."""
    coach = home / COACH
    coach.parent.mkdir(parents=True, exist_ok=True)
    coach.write_text('#!/bin/bash\nexit "${COACH_EXIT:-0}"\n', encoding="utf-8")
    coach.chmod(0o755)
    return coach


def fake_build(home: Path) -> str:
    """INSTALL_BUILD for install.sh: logs its arguments and builds nothing.

    The coach program that install.sh looks for is there, as after a build.
    """
    fake_coach(home)
    build = home / "fake_build.sh"
    build.write_text(
        f'#!/bin/bash\necho "$*" >> "{home}/build.log"\nexit "${{BUILD_EXIT:-0}}"\n',
        encoding="utf-8",
    )
    build.chmod(0o755)
    return str(build)
