"""The ``--tomorrow`` preview window (``_tomorrow``): tomorrow's lock, read-only.

A subclass, like ``EveningGuard``, so the gate's own path is untouched. It
runs in demo mode with ``GuardSeams.preview`` set and ``write_ledger`` off.
Two differences from the plain demo:

* **It re-reads the real ledger every poll.** With ``write_ledger`` off the
  lock harvests nothing itself, and it never reloads its ledger otherwise. The
  one-minute harvester keeps crediting the real file (the preview holds no
  instance lock), so a solve made now shows within a minute as tomorrow's
  dots going down. The read runs on the poll's executor, never on Tk.
* **Its notes start with the day it shows**, so the screen cannot be taken for
  today's lock.

``remembers_study`` is off as well as the demo's own guard on the marker: a
study marker keyed to tomorrow would let tomorrow's real lock arm grab-free.
"""

from __future__ import annotations

from dataclasses import replace
from typing import TYPE_CHECKING, Final

from leetcode_guard import _glyphs as g
from leetcode_guard._daycost import local_today
from leetcode_guard._ledger_io import load_ledger
from leetcode_guard._lock import LeetcodeGuard

if TYPE_CHECKING:
    from datetime import datetime

    from leetcode_guard._poll_worker import PolledWork
    from leetcode_guard._submissions import SolveProbe
    from leetcode_guard._viewmodel import ViewModel

TOMORROW: Final = f"{g.TODAY}+1"
"""The preview's mark: today's sun, one day on."""


def tomorrow_note(moment: datetime) -> str:
    """The first note on the preview: the mark, the weekday and the date."""
    return f"{TOMORROW} {local_today(now=moment):%a %d.%m}"


class TomorrowGuard(LeetcodeGuard):
    """Tomorrow's lock over the real ledger; closable, and it never writes."""

    remembers_study = False

    def poll_work(self) -> PolledWork:
        """Re-read the real ledger, then the ordinary check (executor thread)."""
        self.ledger = load_ledger(self.deps.ledger_path, key_file=self.deps.key_file)
        return super().poll_work()

    def build_model(self, probe: SolveProbe) -> ViewModel:
        """The ordinary model, with the day it shows as the first note."""
        model = super().build_model(probe)
        return replace(model, notes=(tomorrow_note(self.deps.moment()), *model.notes))
