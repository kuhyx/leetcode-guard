"""``scripts/build_dart.sh`` and the command it installs, with a fake SDK.

The script finds its sources beside itself, so every test runs a copy of it in
a throwaway repo. The fake ``dart`` and ``flutter`` log each call and make
empty programs; nothing is compiled and no live copy is touched.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
import shutil
import subprocess

import pytest

SCRIPTS = Path(__file__).resolve().parents[2] / "scripts"

# FAKE_FAIL: a call with this text fails. FAKE_EMPTY: it makes no program.
_FAKE_DART = """#!/bin/bash
echo "dart $*" >> "$FAKE_LOG"
[[ "$1" == --version ]] && { echo "Dart ${FAKE_VERSION:-1}"; exit 0; }
[[ -n "${FAKE_FAIL:-}" && "$*" == *"$FAKE_FAIL"* ]] && exit 9
[[ -n "${FAKE_EMPTY:-}" && "$*" == *"$FAKE_EMPTY"* ]] && { mkdir -p "$6/bundle"; exit 0; }
name="$(basename "$4" .dart)"
mkdir -p "$6/bundle/bin"
printf '#!/bin/bash\\n' > "$6/bundle/bin/$name"
chmod +x "$6/bundle/bin/$name"
"""
_FAKE_FLUTTER = """#!/bin/bash
echo "flutter $*" >> "$FAKE_LOG"
[[ "$1" == pub ]] && exit 0
[[ -n "${FAKE_FAIL:-}" && "$*" == *"$FAKE_FAIL"* ]] && exit 9
out=build/linux/x64/release/bundle
mkdir -p "$out"
printf '#!/bin/bash\\n' > "$out/leetcode_guard_lock"
chmod +x "$out/leetcode_guard_lock"
"""
_PROGRAMS = (
    "bin/leetcode-guard",
    "cli/bin/leetcode_guard",
    "cli/bin/leetcode_guard_web",
    "bin/leetcode-coach",
    "cli/bin/leetcode_coach",
    "hold/bin/exercise_hold",
    "lock/leetcode_guard_lock",
)


def _exe(path: Path, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


@dataclass
class Box:
    """A throwaway repo with the script, and the root its copies go to."""

    tmp: Path
    env: dict[str, str] = field(default_factory=dict)

    @property
    def root(self) -> Path:
        """Where the copies live."""
        return self.tmp / "copies"

    @property
    def source(self) -> Path:
        """One of the files that the guard is built from."""
        return self.tmp / "repo/app/lib/rules.dart"

    def build(self, *args: str, **extra: str) -> subprocess.CompletedProcess[str]:
        """Run the script with ``extra`` on top of the box's environment."""
        script = self.tmp / "repo/scripts/build_dart.sh"
        return subprocess.run(
            [str(script), *args, str(self.root)],
            env={**self.env, **extra},
            capture_output=True,
            text=True,
            check=False,
        )

    def built(self, *args: str, **extra: str) -> str:
        """Run the script, expect success and return the live copy's name."""
        proc = self.build(*args, **extra)
        assert proc.returncode == 0, proc.stderr
        return self.current()

    def current(self) -> str:
        """The name of the copy that the units run."""
        return (self.root / "current").readlink().name

    def copies(self) -> set[str]:
        """The names of all copies on the disk."""
        return {
            path.name
            for path in self.root.iterdir()
            if path.is_dir() and not path.is_symlink()
        }

    def calls(self) -> str:
        """Everything the fake SDK was asked for."""
        return (self.tmp / "calls.log").read_text(encoding="utf-8")


@pytest.fixture
def box(tmp_path: Path) -> Box:
    """The repo, the fake SDK and an empty /proc."""
    repo = tmp_path / "repo"
    for name in ("build_dart.sh", "leetcode_guard_run.sh", "leetcode_coach_run.sh"):
        (repo / "scripts").mkdir(parents=True, exist_ok=True)
        shutil.copy2(SCRIPTS / name, repo / "scripts" / name)
    for name in (
        "app/lib/rules.dart",
        "app/bin/leetcode_guard.dart",
        "app/linux/CMakeLists.txt",
        "app/pubspec.yaml",
        "app/pubspec.lock",
        "leetcode_guard/curriculum.json",
        "leetcode_guard/delayed_checks.json",
        "coach/toolbox.json",
        "coach/answer_key.json",
        "coach/clusters.json",
        "coach/SKILL.md",
        "coach/CLAUDE-post-mortem.md",
        "coach/skeletons/DOCS-sql.md",
    ):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(name, encoding="utf-8")
    _exe(tmp_path / "sdk/dart", _FAKE_DART)
    _exe(tmp_path / "sdk/flutter", _FAKE_FLUTTER)
    (tmp_path / "proc").mkdir()
    (tmp_path / "calls.log").touch()
    return Box(
        tmp_path,
        {
            "HOME": str(tmp_path),
            "PATH": "/usr/bin:/bin",
            "FAKE_LOG": str(tmp_path / "calls.log"),
            "BUILD_DART": str(tmp_path / "sdk/dart"),
            "BUILD_FLUTTER": str(tmp_path / "sdk/flutter"),
            "BUILD_PROC_ROOT": str(tmp_path / "proc"),
        },
    )


def test_the_copy_holds_every_program_and_shared_file(box: Box) -> None:
    """The units, the lock and the web server find all they start."""
    box.built()
    live = box.root / "current"
    for program in _PROGRAMS:
        assert (live / program).stat().st_mode & 0o100, program
    assert (live / "share" / "skeletons" / "DOCS-sql.md").is_file()
    assert {path.name for path in (live / "share").iterdir()} == {
        "CLAUDE-post-mortem.md",
        "SKILL.md",
        "answer_key.json",
        "skeletons",
        "toolbox.json",
        "clusters.json",
        "curriculum.json",
        "delayed_checks.json",
    }


def test_nothing_new_costs_no_build(box: Box) -> None:
    """A deploy without a change to the guard has no build in its 60 s."""
    first = box.built()
    before = box.calls().count(" build ")
    assert box.built() == first
    assert box.calls().count(" build ") == before


@pytest.mark.parametrize("change", ["source", "clusters", "skeleton", "version"])
def test_a_change_makes_a_new_copy(box: Box, change: str) -> None:
    """Sources, the coach's data and texts and the Dart version all count."""
    first = box.built()
    extra = {}
    if change == "source":
        box.source.write_text("new", encoding="utf-8")
    elif change == "clusters":
        (box.tmp / "repo/coach/clusters.json").write_text("[]", encoding="utf-8")
    elif change == "skeleton":
        sheet = box.tmp / "repo/coach/skeletons/DOCS-sql.md"
        sheet.write_text("new", encoding="utf-8")
    else:
        extra = {"FAKE_VERSION": "2"}
    second = box.built(**extra)
    assert second != first
    assert box.copies() == {first, second}


def test_force_never_touches_the_copy_that_may_be_running(box: Box) -> None:
    """The same files built again get a new name; a rerun then has nothing new."""
    first = box.built()
    second = box.built("--force")
    assert second.startswith(f"{first}.")
    assert first in box.copies()
    assert box.built() == second


@pytest.mark.parametrize(
    "broken",
    [
        "bin/leetcode_guard.dart",
        "leetcode_guard_web",
        "leetcode_coach",
        "exercise_hold",
        "linux",
    ],
)
def test_a_failed_build_changes_nothing(box: Box, broken: str) -> None:
    """The builds run side by side; each one's failure must count."""
    first = box.built()
    box.source.write_text("broken", encoding="utf-8")
    proc = box.build(FAKE_FAIL=broken)
    assert proc.returncode != 0
    assert broken in proc.stderr
    assert box.current() == first


def test_a_build_without_its_program_does_not_go_live(box: Box) -> None:
    """The SDK may end well and still leave a program out."""
    first = box.built()
    box.source.write_text("new", encoding="utf-8")
    proc = box.build("--force", FAKE_EMPTY="exercise_hold")
    assert proc.returncode != 0
    assert "made no hold/bin/exercise_hold" in proc.stderr
    assert box.current() == first


def test_old_copies_go_except_one_that_still_runs(box: Box) -> None:
    """The live copy and the one before it stay, and a lock keeps its files."""
    names = []
    for text in ("a", "b", "c"):
        box.source.write_text(text, encoding="utf-8")
        names.append(box.built())
    assert box.copies() == set(names[1:])

    process = box.tmp / "proc/123"
    process.mkdir()
    (process / "exe").symlink_to(
        box.root.resolve() / names[1] / "lock/leetcode_guard_lock"
    )
    for text in ("d", "e"):
        box.source.write_text(text, encoding="utf-8")
        names.append(box.built())
    assert box.copies() == {names[1], *names[3:]}


@pytest.mark.parametrize(
    ("code", "log"),
    [
        (0, ["cli --production --evening"]),
        (3, ["cli --production --evening"]),
        (75, ["cli --production --evening", "lock --production --evening"]),
    ],
)
def test_only_the_code_75_opens_the_window(box: Box, code: int, log: list[str]) -> None:
    """The command line ends with 75 for a lock; the window gets the same words."""
    box.built()
    copy = (box.root / "current").resolve()
    out = box.tmp / "run.log"
    _exe(
        copy / "cli/bin/leetcode_guard",
        f'#!/bin/bash\necho "cli $*" >> "{out}"\nexit {code}\n',
    )
    _exe(
        copy / "lock/leetcode_guard_lock",
        f'#!/bin/bash\necho "lock $*" >> "{out}"\nexit 4\n',
    )
    link = box.tmp / "leetcode-guard"
    link.symlink_to(box.root / "current/bin/leetcode-guard")
    proc = subprocess.run(
        [str(link), "--production", "--evening"], env=box.env, check=False
    )
    assert out.read_text(encoding="utf-8").splitlines() == log
    assert proc.returncode == (4 if code == 75 else code)


def test_the_coach_command_runs_the_program_of_its_copy(box: Box) -> None:
    """Through the link `current`, with every argument passed on."""
    box.built()
    live = box.root / "current"
    _exe(live / "cli/bin/leetcode_coach", '#!/bin/bash\necho "$0 $*"\nexit 3\n')
    proc = subprocess.run(
        [str(live / "bin/leetcode-coach"), "fetch", "two sum"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 3
    assert proc.stdout == f"{live.resolve()}/cli/bin/leetcode_coach fetch two sum\n"


def test_a_retry_builds_only_what_the_failed_pass_did_not(box: Box) -> None:
    """A build that waited too long for its turn must not cost the others again."""
    assert box.build(FAKE_FAIL="exercise_hold").returncode != 0
    before = box.calls().count(" build ")
    box.built()
    assert box.calls().count(" build ") == before + 1
    assert (box.root / "current" / "hold/bin/exercise_hold").is_file()


@pytest.mark.parametrize("why", ["force", "source"])
def test_a_retry_after_a_change_or_by_force_builds_all(box: Box, why: str) -> None:
    """Outputs of other files, or ones the caller distrusts, are not used."""
    assert box.build(FAKE_FAIL="exercise_hold").returncode != 0
    before = box.calls().count(" build ")
    if why == "source":
        box.source.write_text("new", encoding="utf-8")
        box.built()
    else:
        box.built("--force")
    assert box.calls().count(" build ") == before * 2
