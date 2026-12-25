"""install.sh: build the programs, then link and install what runs them.

The real ``main`` runs from a sandbox copy. The build is a fake, and the steps
that would change systemd, i3 or the browser are replaced or only recorded.
"""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess

from _fake_guard import LIVE, fake_build
import pytest

REPO = Path(__file__).resolve().parents[2]
_STEPS = ("link_leetcode_coach.sh", "install_nudge_extension.sh")
_STUBBED = ("ensure_hmac_key", "install_units", "install_coach_relay", "install_tray")


def _run_main(
    tmp_path: Path, *args: str, **extra_env: str
) -> tuple[subprocess.CompletedProcess[str], list[str]]:
    """Run ``main``; also give the steps that ran, in order."""
    repo = tmp_path / "repo"
    (repo / "scripts").mkdir(parents=True)
    shutil.copy(REPO / "install.sh", repo / "install.sh")
    log = tmp_path / "steps.log"
    for name in _STEPS:
        step = repo / "scripts" / name
        step.write_text(f'#!/bin/bash\necho {name} >> "{log}"\n', encoding="utf-8")
        step.chmod(0o755)
    stubs = "; ".join(f'{name}() {{ echo {name} >> "{log}"; }}' for name in _STUBBED)
    script = f'source "$1"; shift; {stubs}; main "$@"'
    proc = subprocess.run(
        ["/bin/bash", "-c", script, "bash", str(repo / "install.sh"), *args],
        env={
            "HOME": str(tmp_path),
            "PATH": "/usr/bin:/bin",
            "INSTALL_BUILD": fake_build(tmp_path),
            **extra_env,
        },
        capture_output=True,
        text=True,
        check=False,
    )
    return proc, log.read_text(encoding="utf-8").split() if log.exists() else []


def test_every_step_runs_after_the_build(tmp_path: Path) -> None:
    """The links and the units need the programs, so the build comes first."""
    proc, steps = _run_main(tmp_path)
    assert proc.returncode == 0, proc.stderr
    assert steps == [_STEPS[0], *_STUBBED, _STEPS[1]]
    link = tmp_path / ".local/bin/leetcode-guard"
    assert link.readlink() == tmp_path / LIVE


@pytest.mark.parametrize(("args", "built_with"), [((), ""), (("--force",), "--force")])
def test_force_is_passed_to_the_build(
    tmp_path: Path, args: tuple[str, ...], built_with: str
) -> None:
    """Without it the build itself decides whether the sources changed."""
    proc, _ = _run_main(tmp_path, *args)
    assert proc.returncode == 0, proc.stderr
    built = (tmp_path / "build.log").read_text(encoding="utf-8")
    assert built.strip() == built_with


def test_a_failed_build_stops_the_install(tmp_path: Path) -> None:
    """The units keep running the copy that is there."""
    proc, steps = _run_main(tmp_path, BUILD_EXIT="1")
    assert proc.returncode != 0
    assert "did not build" in proc.stderr
    assert steps == []


def test_an_unknown_argument_is_refused(tmp_path: Path) -> None:
    """A typo of --force must not look like a forced build."""
    proc, steps = _run_main(tmp_path, "--forse")
    assert proc.returncode != 0
    assert "--forse" in proc.stderr
    assert steps == []
    assert not (tmp_path / "build.log").exists()
