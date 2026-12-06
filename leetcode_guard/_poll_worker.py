"""The poll's disk work, done on the executor so the Tk thread never waits on it.

``perf.slow: slow wait: tk.mainloop`` (c890f31a) came back a fourth time with the
CPU memoised: the Tk thread sat in file I/O (the tutor ledger, the phase file,
the key file, ``fsync``) while the host's disk queue was full. A memo cannot
help, because the memo's key is read from the disk too. So the whole tick that
touches files runs here, beside the network call:

* harvest the probe and mint the theory credits into a private copy of the
  ledger (:func:`~leetcode_guard._ledger_io.snapshot`), saving it;
* decide the day on that copy and write the charge or the progress row;
* read the unit screen and the due cards.

The Tk thread gets a :class:`PolledWork`, appends the new rows to its own ledger
in memory and paints. Both threads save through
:func:`~leetcode_guard._ledger_io.save_ledger`, which keeps rows the other copy
added, so neither drops the other's.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import TYPE_CHECKING, Final, Protocol

from leetcode_guard._daycost import local_today
from leetcode_guard._earned_today import strip_counts
from leetcode_guard._gate import apply_decision
from leetcode_guard._harvest import commit_harvest, harvest
from leetcode_guard._ledger_io import snapshot
from leetcode_guard._lock_progress import record_progress
from leetcode_guard._lock_theory import mint_theory
from leetcode_guard._submissions import ProbeStatus, SolveProbe

if TYPE_CHECKING:
    from leetcode_guard._gate import GateDecision
    from leetcode_guard._ledger import LedgerEntry
    from leetcode_guard._ledger_io import Ledger
    from leetcode_guard._lock_deps import GuardDeps
    from leetcode_guard._lock_phase import PhaseRead
    from leetcode_guard._lock_state import RunState

_logger: Final = logging.getLogger(__name__)


class PollHost(Protocol):
    """What the poll worker reads from the lock."""

    deps: GuardDeps
    ledger: Ledger
    run_state: RunState

    def decide_on(self, ledger: Ledger) -> GateDecision:
        """Today's verdict against ``ledger``; reads the day's files."""


@dataclass(frozen=True)
class PolledWork:
    """What the worker hands the Tk thread; it does no I/O with it."""

    probe: SolveProbe
    """The probe to count; a crashed check is already the unverifiable one."""
    rows: tuple[LedgerEntry, ...] = ()
    """Rows the worker added (and saved): the Tk ledger appends them."""
    gained: bool = False
    """A solve credit landed: the nudge burst waiting for it is over."""
    decision: GateDecision | None = None
    """The day's verdict after those rows; ``None`` = decide on the Tk thread."""
    ids: frozenset[str] = frozenset()
    """The ledger rows ``decision`` was made on: it stands only for the same set."""
    counts: tuple[int, int | None] | None = None
    """The study strip's (owed, done) for ``decision``; ``None`` = read on Tk."""
    phase: PhaseRead | None = None
    """The unit screen and due cards, read while locked; ``None`` = read on Tk."""


def crashed_probe() -> SolveProbe:
    """The unverifiable probe a crashed solve check counts as.

    A ``None`` probe means the check *raised*, and it used to be skipped. That
    skipped the blind-time count and the repaint, so a probe that raised every
    tick -- a bad cookie jar, an SSL failure -- froze the status line and left
    a lock with no exit that looked exactly like a healthy one. A crash is the
    case that most needs a way out.
    """
    _logger.warning(
        "the solve check crashed; counting it as an unverifiable probe "
        "so blind time still accrues and the hatch can still appear"
    )
    return SolveProbe(
        status=ProbeStatus.UNVERIFIABLE,
        submissions=(),
        reason="the solve check crashed -- see the log",
    )


def decide_and_write(host: PollHost, ledger: Ledger) -> GateDecision:
    """Decide the day on ``ledger`` and write what the verdict calls for.

    An unlocked day with a charge saves it (and decides again, as the caller
    used to after saving); a locked one signs its progress row.
    """
    decision = host.decide_on(ledger)
    deps = host.deps
    if decision.locked:
        record_progress(ledger, decision, deps, demo=host.run_state.demo)
    elif decision.charge is not None and deps.write_ledger:
        apply_decision(ledger, decision, deps.ledger_path)
        decision = host.decide_on(ledger)
    return decision


def prepare(host: PollHost, raw: SolveProbe | None) -> PolledWork:
    """Everything the tick does with files; never raises.

    ``raw`` is what the solve check returned, ``None`` when it raised. A failure
    inside returns the probe alone: the Tk thread then does the rest itself, as
    it did before the work moved here.
    """
    probe = crashed_probe() if raw is None else raw
    try:
        return _prepare(host, probe)
    except Exception:  # pylint: disable=broad-exception-caught
        _logger.exception("the poll's disk work failed; the Tk thread redoes it")
        return PolledWork(probe=probe)


def _prepare(host: PollHost, probe: SolveProbe) -> PolledWork:
    """The body of :func:`prepare`, free to raise."""
    deps = host.deps
    work = snapshot(host.ledger)
    before = set(work.entries)
    gained = False
    if deps.write_ledger:
        moment = deps.moment()
        result = harvest(
            work,
            probe,
            day=local_today(now=moment),
            now=moment,
            key_file=deps.key_file,
        )
        commit_harvest(work, result, deps.ledger_path)
        mint_theory(work, deps, demo=host.run_state.demo)
        gained = bool(result.gained)
    decision = decide_and_write(host, work)
    return PolledWork(
        probe=probe,
        rows=tuple(e for key, e in work.entries.items() if key not in before),
        gained=gained,
        decision=decision,
        ids=frozenset(work.entries),
        counts=(
            strip_counts(work, decision, key_file=deps.key_file)
            if decision.locked
            else None
        ),
        phase=host.run_state.phases.read_now() if decision.locked else None,
    )
