"""Starting and stopping ``exercise_hold``, with small scripts in its place.

``scripts/verify_exercise_hold.py`` runs the real one on a real i3.
"""

from __future__ import annotations

import logging
from pathlib import Path
from types import SimpleNamespace

import pytest

from leetcode_guard import _hold
from leetcode_guard._hold import (
    ScreenHold,
    release_screen,
    screen_held,
    tab_offered,
    turn_tab,
)
from leetcode_guard._tutor_task import TutorTask


def program(tmp_path: Path, body: str) -> Path:
    """A stand-in for the built Dart program."""
    path = tmp_path / "exercise_hold"
    path.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
    path.chmod(0o755)
    return path


def seams(hold: ScreenHold | None) -> SimpleNamespace:
    """``GuardDeps`` as far as the two helpers look."""
    return SimpleNamespace(seams=SimpleNamespace(hold=hold))


@pytest.mark.parametrize(("code", "expected"), [(0, True), (3, False)])
def test_ready_is_what_the_check_says(tmp_path, code, expected):
    """3: the i3 config has no exercise mode, so the page opens as before."""
    hold = ScreenHold(program(tmp_path, f'test "$1" = --check && exit {code}'))
    assert hold.ready() is expected


def test_not_built_is_not_ready(tmp_path):
    """A PC without the Dart build keeps the plain browser."""
    assert not ScreenHold(tmp_path / "missing").ready()


def test_a_hung_i3_is_not_ready(tmp_path, monkeypatch, caplog):
    """Open must still open something."""
    monkeypatch.setattr(_hold, "ANSWER_S", 0.05)
    with caplog.at_level(logging.WARNING):
        assert not ScreenHold(program(tmp_path, "exec sleep 5")).ready()
    assert "no answer" in caplog.text


def test_it_holds_until_stopped(tmp_path):
    """The hold gets the address, and its pipe closes when the lock lets go."""
    out = tmp_path / "out"
    hold = ScreenHold(
        program(tmp_path, f'trap "" TERM\necho "$@" >{out}\ncat\necho end >>{out}')
    )
    assert not screen_held(seams(hold))
    process = hold.start("https://x/")
    assert process is hold.process
    assert screen_held(seams(hold))
    while not out.exists() or not out.read_text(encoding="utf-8"):
        assert process.poll() is None
    release_screen(seams(hold))
    release_screen(seams(hold))  # a second time does nothing
    process.wait(5)
    assert out.read_text(encoding="utf-8") == "--url https://x/\nend\n"
    assert hold.process is None
    assert not hold.active


def test_a_second_exercise_replaces_the_first(tmp_path):
    """One hold per lock."""
    hold = ScreenHold(program(tmp_path, "exec cat"))
    first, second = hold.start("a"), hold.start("b")
    first.wait(5)
    assert hold.process is second
    second.kill()
    second.wait()
    assert not hold.active
    hold.stop()


def test_the_tutor_is_held_with_its_task(tmp_path):
    """The task lives as long as its hold: a page after it has none."""
    out = tmp_path / "out"
    hold = ScreenHold(program(tmp_path, f'echo "$@" >>{out}\nexec cat'))
    task = TutorTask("prefix-sums", review=False)
    first = hold.start_tutor("/learn/s/m", task)
    assert hold.task == task
    while not out.exists() or not out.read_text(encoding="utf-8"):
        assert first.poll() is None
    hold.start("https://x/")
    assert hold.task is None
    hold.stop()
    assert out.read_text(encoding="utf-8").startswith("--tutor /learn/s/m\n")


def test_a_program_that_does_not_start_is_not_tried_again(tmp_path, caplog):
    """Not executable: logged once, then the plain browser."""
    path = program(tmp_path, "exit 0")
    hold = ScreenHold(path)
    assert hold.ready()
    path.chmod(0o644)
    assert hold.start("a") is None
    path.chmod(0o755)
    assert not hold.ready()
    assert "could not start the exercise screen" in caplog.text


def test_giving_up_frees_the_shortcuts(tmp_path, monkeypatch):
    """A killed hold leaves the i3 mode on; nobody else turns it off."""
    asked = []
    monkeypatch.setattr(_hold, "_run", lambda *command: asked.append(command))
    hold = ScreenHold(program(tmp_path, "exit 4"))
    hold.start("a").wait(5)
    hold.give_up()
    assert asked == [("i3-msg", 'mode "default"')]
    assert not hold.ready()
    assert hold.process is None


def test_only_the_i3_of_its_own_display_is_asked(tmp_path, monkeypatch):
    """A lock on a hidden display inherits the real desktop's ``I3SOCK``."""
    monkeypatch.setenv("I3SOCK", "/the/real/desktop")
    hold = ScreenHold(program(tmp_path, 'test -z "$I3SOCK" || exit 9'))
    assert hold.ready()
    assert hold.start("a").wait(5) == 0
    hold.stop()


def test_a_lock_without_a_hold(tmp_path):
    """Tests and the demo: nothing is held and nothing has to be released."""
    assert not screen_held(seams(None))
    assert not tab_offered(seams(None))
    turn_tab(seams(None))
    release_screen(seams(None))
    assert Path(_hold.PROGRAM).name == "exercise_hold"


def test_a_process_without_a_pipe_still_stops(tmp_path):
    """``stop`` ends whatever is there."""
    hold = ScreenHold(program(tmp_path, "exec cat"))
    process = hold.start("a")
    pipe, process.stdin = process.stdin, None
    hold.stop()
    assert process.wait(5) != 0
    pipe.close()


def test_turning_the_tab_is_one_line_to_the_hold(tmp_path):
    """The line ``hold_main.dart`` reads; after the end there is nothing to tell."""
    out = tmp_path / "out"
    hold = ScreenHold(program(tmp_path, f"read line\necho $line >{out}"))
    assert not tab_offered(seams(hold))
    turn_tab(seams(hold))
    process = hold.start("https://x/")
    assert tab_offered(seams(hold))
    turn_tab(seams(hold))
    assert process.wait(5) == 0
    assert out.read_text(encoding="utf-8") == "tab\n"
    assert not tab_offered(seams(hold))
    turn_tab(seams(hold))  # the other end of the pipe is closed
    hold.stop()


def test_the_held_tutor_has_no_extra_tab(tmp_path):
    """Its screen is the lesson alone."""
    hold = ScreenHold(program(tmp_path, "exec cat"))
    process = hold.start_tutor("/learn/s/m", None)
    assert screen_held(seams(hold))
    assert not tab_offered(seams(hold))
    hold.stop()
    process.wait(5)
