"""Tests for scripts/deploy.sh, the `- deploy:` line in CLAUDE.md.

The sandbox (fake systemctl and curl; throwaway clone) lives in
``_deploy_fixtures``.
"""

from __future__ import annotations

import os
import subprocess
from typing import TYPE_CHECKING

from _deploy_fixtures import (
    REPO,
    SCRIPT,
    Env,
    git,
    make_sandbox,
    push_new_commit,
    run_deploy,
)
import pytest

if TYPE_CHECKING:
    from pathlib import Path


@pytest.fixture(name="sandbox")
def fixture_sandbox(tmp_path: Path) -> Env:
    """A bare origin, a clean live clone of it, and the fakes."""
    return make_sandbox(tmp_path)


def test_pulls_installs_restarts_and_passes(sandbox: Env, tmp_path: Path) -> None:
    """C1: a clean clone behind origin is fast-forwarded and deployed."""
    head = push_new_commit(sandbox, tmp_path)
    proc = run_deploy(sandbox)
    assert proc.returncode == 0, proc.stderr
    assert git(sandbox.live, "rev-parse", "HEAD").strip() == head
    calls = sandbox.log.read_text(encoding="utf-8")
    assert "install.sh" in calls
    assert (
        "systemctl --user restart leetcode-guard-web.service"
        " leetcode-coach-relay.service" in calls
    )
    assert "systemctl --user enable --now leetcode-guard-snapshot.path" in calls
    assert "health OK" in proc.stderr


def test_force_reaches_install(sandbox: Env) -> None:
    """`deploy.sh --force` is the full-reinstall path; a plain run passes nothing."""
    assert run_deploy(sandbox).returncode == 0
    assert "install.sh --force" not in sandbox.log.read_text(encoding="utf-8")
    proc = subprocess.run([str(SCRIPT), "--force"], env=sandbox.env, check=False)
    assert proc.returncode == 0
    assert "install.sh --force" in sandbox.log.read_text(encoding="utf-8")


def test_never_starts_the_lock_service(sandbox: Env) -> None:
    """C8: leetcode-guard.service would pop a lock on the live display."""
    proc = run_deploy(sandbox)
    assert proc.returncode == 0, proc.stderr
    for line in sandbox.log.read_text(encoding="utf-8").splitlines():
        if line.startswith("systemctl") and any(
            verb in line for verb in (" start", " restart")
        ):
            assert " leetcode-guard.service" not in line, line


def test_dirty_clone_refuses_and_keeps_the_edit(sandbox: Env) -> None:
    """C5: an uncommitted edit stops the deploy before any install."""
    edit = sandbox.live / "install.sh"
    edit.write_text(edit.read_text(encoding="utf-8") + "# mine\n", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert "dirty" in proc.stderr
    assert "# mine" in edit.read_text(encoding="utf-8")
    assert "install.sh" not in sandbox.log.read_text(encoding="utf-8")


def test_an_app_edit_does_not_block_the_deploy(sandbox: Env, tmp_path: Path) -> None:
    """What the guard is not built from is not deployed here; another session's
    uncommitted edit there is pulled past and kept (2026-11-21 red deploy)."""
    head = push_new_commit(sandbox, tmp_path)
    edit = sandbox.live / "app" / "README.md"
    edit.write_text("mine\n", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode == 0, proc.stderr
    assert git(sandbox.live, "rev-parse", "HEAD").strip() == head
    assert edit.read_text(encoding="utf-8") == "mine\n"


def test_a_toolbox_entry_does_not_block_the_deploy(
    sandbox: Env, tmp_path: Path
) -> None:
    """`leetcode-coach toolbox add` writes into the live clone: the entry stays."""
    head = push_new_commit(sandbox, tmp_path)
    toolbox = sandbox.live / "coach" / "toolbox.json"
    toolbox.write_text("mine\n", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode == 0, proc.stderr
    assert "coach/toolbox.json holds entries" in proc.stderr
    assert git(sandbox.live, "rev-parse", "HEAD").strip() == head
    assert toolbox.read_text(encoding="utf-8") == "mine\n"


@pytest.mark.parametrize("name", ["app/lib/guard/rules.dart", "app/pubspec.yaml"])
def test_an_edit_of_the_guards_own_sources_refuses(sandbox: Env, name: str) -> None:
    """The live guard is built from them: half an edit must not go live."""
    edit = sandbox.live / name
    edit.write_text("mine\n", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert name in proc.stderr
    assert edit.read_text(encoding="utf-8") == "mine\n"
    assert "install.sh" not in sandbox.log.read_text(encoding="utf-8")


def test_a_new_file_beside_the_guards_sources_refuses(sandbox: Env) -> None:
    """An untracked file is built in as well."""
    (sandbox.live / "app/lib/guard/more.dart").write_text("x", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert "more.dart" in proc.stderr


def test_an_app_edit_the_pull_would_overwrite_refuses(
    sandbox: Env, tmp_path: Path
) -> None:
    """git refuses to overwrite it; the deploy stops before any install."""
    push_new_commit(sandbox, tmp_path, "app/README.md")
    edit = sandbox.live / "app" / "README.md"
    edit.write_text("mine\n", encoding="utf-8")
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert edit.read_text(encoding="utf-8") == "mine\n"
    assert "install.sh" not in sandbox.log.read_text(encoding="utf-8")


def test_diverged_clone_refuses(sandbox: Env, tmp_path: Path) -> None:
    """A local commit the origin lacks is not a fast-forward: fail, no reset."""
    push_new_commit(sandbox, tmp_path)
    (sandbox.live / "local.txt").write_text("y", encoding="utf-8")
    git(sandbox.live, "add", ".")
    git(sandbox.live, "commit", "-qm", "local")
    local = git(sandbox.live, "rev-parse", "HEAD").strip()
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert "fast-forward" in proc.stderr
    assert git(sandbox.live, "rev-parse", "HEAD").strip() == local


@pytest.mark.parametrize(
    ("extra", "named"),
    [
        ({"FAKE_CURL_FAIL": "8771"}, "web"),
        ({"FAKE_CURL_FAIL": "8777"}, "relay"),
        ({"FAKE_DEAD": "leetcode-guard-harvest.timer"}, "harvest.timer"),
        ({"FAKE_DEAD": "leetcode-guard-snapshot.path"}, "snapshot.path"),
        ({"FAKE_STALE": "1"}, "not restarted"),
        ({"GUARD_EXIT": "3"}, "--status ended with 3"),
    ],
)
def test_failing_health_check_is_named(
    sandbox: Env, extra: dict[str, str], named: str
) -> None:
    """C6: any failed health check exits non-zero and says which one."""
    proc = run_deploy(sandbox, **extra)
    assert proc.returncode != 0
    assert named in proc.stderr


@pytest.mark.parametrize("answer", ["1", "2"])
def test_a_guard_that_asks_for_work_is_healthy(sandbox: Env, answer: str) -> None:
    """--status ends with 1 or 2 when something is due: an answer, no fault."""
    proc = run_deploy(sandbox, GUARD_EXIT=answer)
    assert proc.returncode == 0, proc.stderr


def test_rerun_is_idempotent(sandbox: Env) -> None:
    """C7: two runs in a row both pass; the second moves nothing in git."""
    first = run_deploy(sandbox)
    before = git(sandbox.live, "rev-parse", "HEAD")
    second = run_deploy(sandbox)
    assert (first.returncode, second.returncode) == (0, 0), second.stderr
    assert git(sandbox.live, "rev-parse", "HEAD") == before
    assert not git(sandbox.live, "status", "--porcelain")


def test_claude_md_names_the_script() -> None:
    """C10: Ship runs exactly this line, and the release starts with deploy.sh."""
    text = (REPO / "CLAUDE.md").read_text(encoding="utf-8")
    assert "- deploy: `scripts/release.sh`" in text
    release = REPO / "scripts" / "release.sh"
    assert '"$here/deploy.sh" "$@"' in release.read_text(encoding="utf-8").splitlines()
    assert os.access(release, os.X_OK)
    assert os.access(SCRIPT, os.X_OK)


def test_a_coach_program_that_does_not_run_fails_the_deploy(tmp_path: Path) -> None:
    """The relay unit, the skill and the Stop hook all start this program."""
    sandbox = make_sandbox(tmp_path)
    proc = run_deploy(sandbox, COACH_EXIT="1")
    assert proc.returncode != 0
    assert "leetcode-coach does not run" in proc.stderr


def test_a_coach_link_that_leads_elsewhere_fails_the_deploy(tmp_path: Path) -> None:
    """A link still on the old package means the old coach is live."""
    sandbox = make_sandbox(tmp_path)
    link = tmp_path / ".local" / "bin" / "leetcode"
    link.unlink()
    link.symlink_to("/usr/bin/true")
    proc = run_deploy(sandbox)
    assert proc.returncode != 0
    assert "does not lead to" in proc.stderr
