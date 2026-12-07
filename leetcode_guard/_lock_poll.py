"""What the guard does with each probe: seed, decide, paint, release.

Split out of ``_lock.py`` for the 250-line cap, along the seam ``ReleaseMixin``
and ``StudyMixin`` already use. ``_lock.py`` keeps construction, the surface
callbacks and the Tk lifecycle; this is the tick.
"""

from __future__ import annotations

from dataclasses import replace
import logging
import time
from typing import TYPE_CHECKING, Any, Final

from leetcode_guard._daycost import local_today
from leetcode_guard._delayed_view import ledger_credits, view_solved
from leetcode_guard._difficulty_resolve import resolve_probe
from leetcode_guard._escape_flow import is_offerable
from leetcode_guard._gate_today import decide_today
from leetcode_guard._harvest import SeedStamp, needs_seeding, seed_ledger
from leetcode_guard._ledger_io import append, solved_slugs
from leetcode_guard._poll_worker import PolledWork, decide_and_write, prepare
from leetcode_guard._submissions import ProbeStatus, SolveProbe, fetch_recent_ac
from leetcode_guard._view_update import apply_viewmodel
from leetcode_guard._viewmodel import build_viewmodel
from leetcode_guard._viewmodel_source import ViewSource

if TYPE_CHECKING:
    from collections.abc import Callable

    from leetcode_guard._gate import GateDecision
    from leetcode_guard._ledger_io import Ledger
    from datetime import date

    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_phase import PhaseRead
    from leetcode_guard._lock_state import EscapeKit, OutageState, RunState
    from leetcode_guard._poller import SolvePoller
    from leetcode_guard._view_group import FrameGroup
    from leetcode_guard._viewmodel import ViewModel

_logger: Final = logging.getLogger(__name__)

_UNLOCK_LINGER_MS = 3000
"""How long the "unlocked" screen stays up: long enough to read, not stuck."""


class PollMixin:
    """The tick half of :class:`~leetcode_guard._lock.LeetcodeGuard`.

    Reads the attributes below from the class it is mixed into and calls back
    into the release and study halves. Declared rather than assumed: a mixin
    that silently expects attributes breaks on a refactor, quietly.
    """

    deps: GuardDeps
    ledger: Ledger
    escape: EscapeKit
    outage: OutageState
    run_state: RunState
    poller: SolvePoller
    frames: FrameGroup
    model: ViewModel
    root: Any
    repaint: Callable[[SolveProbe, PhaseRead | None], None]
    _blind_seconds: Callable[[], float]
    _blind_for_long_enough: Callable[[], bool]
    incident_form_due: Callable[[], bool]
    _handle_outage: Callable[[], None]
    _end_study: Callable[[], None]
    _end_burst: Callable[[], None]
    refresh_strip: Callable[[], None]
    _last_probe: SolveProbe
    clear_outage: Callable[[], None]
    close: Callable[[], None]
    _worker_counts: tuple[int, int | None] | None
    _decided: tuple[date, frozenset[str], GateDecision] | None = None
    """The verdict the poll worker reached, with the day and the ledger rows it
    holds for: :meth:`decision` answers from it so the Tk thread reads no file."""

    def _maybe_seed(self) -> None:
        """Initialise a brand-new ledger so the first run still gates."""
        if not (self.deps.write_ledger and needs_seeding(self.ledger)):
            return
        seed_ledger(
            self.ledger,
            self.deps.probe,
            stamp=SeedStamp(
                day=local_today(now=self.deps.moment()),
                now=self.deps.moment(),
                key_file=self.deps.key_file,
            ),
            path=self.deps.ledger_path,
        )

    def decision(self) -> GateDecision:
        """Today's verdict against the current ledger.

        The poll worker has just decided it (``_poll_worker``): that answer
        stands while the day and the ledger's rows are the ones it saw, so the
        paint path never reads the day's files on the Tk thread (c890f31a).
        """
        cached = self._decided
        day = local_today(now=self.deps.moment())
        if cached is not None and cached[0] == day and cached[1] == self._row_ids():
            return cached[2]
        return self.decide_on(self.ledger)

    def _row_ids(self) -> frozenset[str]:
        return frozenset(self.ledger.entries)

    def decide_on(self, ledger: Ledger) -> GateDecision:
        """Today's verdict against ``ledger``, read fresh (any thread)."""
        moment = self.deps.moment()
        day = local_today(now=moment)
        return decide_today(
            ledger,
            day=day,
            now=moment,
            key_file=self.deps.key_file,
            demo=self.run_state.demo and not self.deps.seams.preview,
        )

    def build_model(self, probe: SolveProbe) -> ViewModel:
        """Render the current state."""
        model = build_viewmodel(
            self.decision(),
            ViewSource(
                self.deps.pool,
                self.deps.auth,
                # Every unsolved problem: the surface scrolls (``_view_scroll``).
                limit=len(self.deps.pool.problems),
                solved_slugs=self._solved_slugs(probe),
                phase=self.run_state.phases.view,
                review=self.run_state.phases.review,
            ),
            probe,
            checked_at=self.deps.moment(),
            show_escape=self.should_offer_escape(),
        )
        if self.outage.note is None:
            return model
        return replace(model, notes=(*model.notes, self.outage.note))

    def _solved_slugs(self, probe: SolveProbe) -> frozenset[str]:
        """Everything known to be solved right now, from both sources.

        The union, for the reason ``_cli`` already unions them when the pool is
        first resolved: the ledger survives an expired session but only ever
        saw what the recent-AC feed returned, and the demo deletes its ledger
        on every run. Probing alone would lose the seeded history; the ledger
        alone lags a solve by one harvest, and an unverifiable probe harvests
        nothing at all.
        """
        known = solved_slugs(self.ledger) | frozenset(
            item.title_slug for item in probe.submissions
        )
        # An offered delayed check is solved already; it stays on the list
        # until a solve at or after its offer (``_delayed_view``).
        times = [
            (slug, credit.at)
            for slug, credits in ledger_credits(self.ledger).items()
            for credit in credits
        ]
        times.extend(
            (item.title_slug, float(item.timestamp)) for item in probe.submissions
        )
        return view_solved(known, self.deps.pool.delayed, times)

    def should_offer_escape(self) -> bool:
        """Whether the hatch is currently visible."""
        if self.incident_form_due():
            # Not subject to the ordinary budget: this is the offline path's
            # only exit, and refusing it is what made the lock a trap.
            return True
        return is_offerable(
            self.escape.tracker,
            elapsed_seconds=time.monotonic() - self.run_state.started,
            # hasattr because the first model is built before the poller
            # exists; treating that as "not blind yet" is correct.
            unverifiable_seconds=self._blind_seconds()
            if hasattr(self, "poller")
            else 0.0,
        )

    def check(self) -> SolveProbe:
        """The blocking network call. Runs on the executor, never on Tk."""
        probe = fetch_recent_ac(self.deps.post, self.deps.username)
        if self.deps.write_ledger:
            # Executor thread, before the credit is harvested: a Medium solve
            # must already price as 2 when ``_decision`` runs on the Tk thread.
            moment = self.deps.moment()
            resolve_probe(
                probe,
                post=self.deps.post,
                now=moment,
                key_file=self.deps.key_file,
            )
        return probe

    def poll_work(self) -> PolledWork:
        """What the poller runs on the executor: the check, then the disk work."""
        try:
            probe = self.check()
        except Exception:  # pylint: disable=broad-exception-caught
            _logger.exception("the solve check raised; treating it as unverifiable")
            probe = None
        return prepare(self, probe)

    def deliver_poll_result(self, result: PolledWork | SolveProbe | None) -> None:
        """What the poller calls: :meth:`on_poll_result` in two Tk callbacks.

        The harvest/theory half and the decide/paint half together ran ~100 ms
        of CPU in one callback, which a loaded host stretched past 1 s
        (c890f31a). Between them Tk gets to run its other timers.
        """
        polled = result if isinstance(result, PolledWork) else prepare(self, result)
        if self._fold_probe(polled):
            self.root.after(0, lambda: self._decide_and_paint(polled))

    def on_poll_result(self, result: PolledWork | SolveProbe | None) -> None:
        """Fold one probe into the ledger and repaint, in one go."""
        polled = result if isinstance(result, PolledWork) else prepare(self, result)
        if self._fold_probe(polled):
            self._decide_and_paint(polled)

    def _fold_probe(self, polled: PolledWork) -> bool:
        """First half: count the probe, take the worker's rows; ``False`` ends the poll.

        Memory only: the worker already read, harvested, minted and saved. The
        lock closing in an outage ends the poll before the rows are taken.
        """
        probe = polled.probe
        usable = probe.status is ProbeStatus.OK
        if usable or not self.poller.last_was_poke:
            # A failed *extra* probe is not blind time: blind seconds are
            # counted in poll intervals, so letting a burst of nudges count
            # would buy the escape hatch in seconds.
            self.poller.state.record(usable=usable)
        if probe.status is ProbeStatus.OK:
            self.clear_outage()
        elif self._blind_for_long_enough():
            self._handle_outage()
            if self.run_state.closed:
                return False
        append(self.ledger, list(polled.rows))
        if polled.gained:
            self._end_burst()
        return True

    def _decide_and_paint(self, polled: PolledWork) -> None:
        """Second half: take the day's verdict, then release or repaint."""
        if self.run_state.closed:
            return
        probe = polled.probe
        decision = polled.decision
        if decision is None or polled.ids != self.ledger.entries.keys():
            # The worker failed, or the Tk thread added a row since it decided
            # (an outage settling the day): decide again here, as before.
            decision = decide_and_write(self, self.ledger)
        self._decided = (decision.day, self._row_ids(), decision)
        if not decision.locked:
            self._release(probe)
            return
        self._last_probe = probe
        # The strip's dots, counted by the worker for this very decision.
        self._worker_counts = polled.counts if decision is polled.decision else None
        self.repaint(probe, polled.phase)

    def _release(self, probe: SolveProbe) -> None:
        """Show the unlocked screen briefly, then let go.

        A solve landing mid-study is the *primary* way study mode ends, so the
        lock is put back first: the unlocked screen has to be on a surface that
        is actually mapped, or the good news flashes onto a hidden window and
        the user never sees why the machine came back.
        """
        self._end_study()
        self.model = self.build_model(probe)
        apply_viewmodel(self.frames.views.values(), self.model)
        self.root.after(_UNLOCK_LINGER_MS, self.close)
