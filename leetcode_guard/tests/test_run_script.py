"""run.sh reuses install.sh's dependency steps by sourcing them.

It called ``preserve_editable_gatelock``, which install.sh stopped defining
when the restore became ``preserve_editable <module> <src>`` (f7edb52): the
call died with "command not found" and, because the pip step before it had
already run, ``./run.sh`` stopped half-way. The fake python logs its args.
"""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import time

from leetcode_guard.tests._fake_guard import fake_build, fake_guard

REPO = Path(__file__).resolve().parents[2]
_FAKE_PYTHON = '#!/bin/bash\necho "$*" >> "$PY_LOG"\nexit "${PY_EXIT:-0}"\n'
_FAKE_LAUNCHER = '#!/bin/bash\necho launched >> "$APP_CALLS"\n'


def _run(
    tmp_path: Path,
    *args: str,
    extra_env: dict[str, str] | None = None,
) -> tuple[subprocess.CompletedProcess[str], list[str]]:
    repo = tmp_path / "repo"
    (repo / "scripts").mkdir(parents=True)
    for name in ("run.sh", "install.sh", "scripts/install_mcp_phase.sh"):
        shutil.copy(REPO / name, repo / name)
    python = tmp_path / "python3"
    python.write_text(_FAKE_PYTHON, encoding="utf-8")
    python.chmod(0o755)
    (repo / "pyproject.toml").write_text("[project]\nname = 'x'\n", encoding="utf-8")
    for name in ("gatelock", "leetcode_coach"):
        (tmp_path / "src/utils" / name).mkdir(parents=True)
    fake_guard(tmp_path)
    log = tmp_path / "py.log"
    proc = subprocess.run(
        ["/bin/bash", str(repo / "run.sh"), *args],
        env={
            "HOME": str(tmp_path),
            "PATH": "/usr/bin:/bin",
            "PY_LOG": str(log),
            "INSTALL_PYTHON": str(python),
            "INSTALL_BUILD": fake_build(tmp_path),
            **(extra_env or {}),
        },
        capture_output=True,
        text=True,
        check=False,
    )
    return proc, log.read_text(encoding="utf-8").splitlines() if log.exists() else []


def test_run_sh_restores_both_editable_installs_then_shows_the_status(
    tmp_path: Path,
) -> None:
    """The dependency step ends in the restore of gatelock and leetcode_coach."""
    proc, calls = _run(tmp_path)
    assert proc.returncode == 0, proc.stderr
    for name in ("gatelock", "leetcode_coach"):
        src = f"{tmp_path}/src/utils/{name}"
        restore = f"-m pip install --user --break-system-packages -q --no-deps -e {src}"
        assert restore in calls
    assert calls[-1] == "guard --status"
    assert (tmp_path / "build.log").exists()


def test_the_docs_name_the_function_install_sh_defines() -> None:
    """AGENTS.md pointed at a function that no longer exists."""
    text = (REPO / "AGENTS.md").read_text(encoding="utf-8")
    assert "preserve_editable_gatelock" not in text
    assert "`preserve_editable`" in text


def _launcher_env(tmp_path: Path) -> tuple[dict[str, str], Path]:
    """A fake app launcher on a display nothing serves, so wmctrl finds no window."""
    launcher = tmp_path / "launch_app.sh"
    launcher.write_text(_FAKE_LAUNCHER, encoding="utf-8")
    launcher.chmod(0o755)
    calls = tmp_path / "app.calls"
    env = {
        "DISPLAY": ":nonexistent",
        "RUN_APP_LAUNCHER": str(launcher),
        "APP_CALLS": str(calls),
    }
    return env, calls


def _launched(calls: Path) -> list[str]:
    """The launcher runs detached (setsid -f); wait briefly for its line."""
    for _ in range(50):
        if calls.exists():
            return calls.read_text(encoding="utf-8").splitlines()
        time.sleep(0.05)
    return []


def test_run_sh_opens_the_status_app_after_the_status(tmp_path: Path) -> None:
    """kuhy expects ./run.sh to bring up the app window, not only the text."""
    env, calls = _launcher_env(tmp_path)
    proc, py_calls = _run(tmp_path, "--no-install", extra_env=env)
    assert proc.returncode == 0, proc.stderr
    assert py_calls == ["guard --status"]
    assert _launched(calls) == ["launched"]
    assert "app: opening the status window" in proc.stdout


def test_a_locked_status_still_opens_the_app_and_keeps_its_exit_code(
    tmp_path: Path,
) -> None:
    """--status exits 1 when locked; set -e must not skip the window."""
    env, calls = _launcher_env(tmp_path)
    proc, _ = _run(tmp_path, "--no-install", extra_env={**env, "GUARD_EXIT": "1"})
    assert proc.returncode == 1
    assert _launched(calls) == ["launched"]


def test_no_gui_prints_the_status_only(tmp_path: Path) -> None:
    """--no-gui is not passed on to --status and opens nothing."""
    env, calls = _launcher_env(tmp_path)
    proc, py_calls = _run(tmp_path, "--no-install", "--no-gui", extra_env=env)
    assert proc.returncode == 0, proc.stderr
    assert py_calls == ["guard --status"]
    time.sleep(0.3)
    assert not calls.exists()


def test_without_a_display_the_window_is_skipped_with_a_note(tmp_path: Path) -> None:
    """Over ssh there is no X: say so instead of failing."""
    env, calls = _launcher_env(tmp_path)
    del env["DISPLAY"]
    proc, _ = _run(tmp_path, "--no-install", extra_env=env)
    assert proc.returncode == 0, proc.stderr
    assert "app: no X display" in proc.stdout
    time.sleep(0.3)
    assert not calls.exists()
