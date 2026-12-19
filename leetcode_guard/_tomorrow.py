"""``--tomorrow``: open tomorrow's lock window today, writing nothing.

The bare demo cannot say what the gate will want tomorrow: it deletes its
ledger every run, so its price, debt, unit and list come from a fixture. This
opens the same window over the REAL ledger, with the clock one day ahead:

* **Read-only.** ``write_ledger`` is off: no harvest, charge, seed, settle or
  sync. A day the balance covers releases the window and writes nothing:
  tomorrow's own run takes the charge, as it would anyway.
* **Demo safety.** A close button, a local grab, VT switching left alone, no
  study marker, and the demo escape and incident files, so the preview can
  neither trap you nor spend a real escape.
* **Fast.** The list comes from the pool cache with no live check (as for
  ``--status``); only the recent-solves probe runs before the window.
* **No instance lock.** Holding it stands the one-minute harvester down, and
  a solve made while the preview is open would then go uncredited.
  ``TomorrowGuard`` re-reads the ledger the harvester writes.

Banking ahead needs no code: credits carry, and a day whose price the balance
covers unlocks at its first run (``decide``). This only makes it visible.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import TYPE_CHECKING, Final

from leetcode_guard._constants import (
    DEMO_ESCAPE_HISTORY_FILE,
    DEMO_NETWORK_INCIDENTS_FILE,
    EXIT_OK,
    LEDGER_FILE,
    POOL_CACHE_FILE,
)
from leetcode_guard._daycost import local_today, weekday_name
from leetcode_guard._evening import EXIT_NO_X
from leetcode_guard._gate_state import GateState
from leetcode_guard._gate_today import decide_today
from leetcode_guard._ledger_io import load_ledger, solved_slugs
from leetcode_guard._lock_deps import GuardDeps, GuardSeams
from leetcode_guard._lock_tomorrow import TomorrowGuard
from leetcode_guard._pool_resolve import SolvedKnowledge, resolve_pool
from leetcode_guard._settings import build_client
from leetcode_guard._submissions import fetch_recent_ac
from leetcode_guard._unit_view import unit_view
from leetcode_guard._x_probe import no_display

if TYPE_CHECKING:
    from datetime import date

    from leetcode_guard._gate import GateDecision

AHEAD: Final = timedelta(days=1)


def tomorrow_now() -> datetime:
    """This moment one day on: the preview's clock, asked afresh each time."""
    return datetime.now().astimezone() + AHEAD


def tomorrow() -> date:
    """Tomorrow's local date: the day whose minutes the unit screen counts."""
    return local_today(now=tomorrow_now())


def summary(decision: GateDecision) -> str:
    """One line on tomorrow: what it costs and what is still to earn."""
    day = decision.day
    when = f"tomorrow {weekday_name(day)} {day.isoformat()}"
    if decision.state is GateState.LOCKED_INSUFFICIENT:
        return f"{when}: {decision.reason}; earn {decision.needed} more to free it"
    if decision.locked:
        return f"{when}: locked -- {decision.reason}"
    return f"{when}: free -- {decision.state.value} ({decision.reason})"


def decide_tomorrow() -> GateDecision:
    """Tomorrow's verdict on the real ledger, as its first run will see it."""
    moment = tomorrow_now()
    ledger = load_ledger(LEDGER_FILE)
    return decide_today(ledger, day=local_today(now=moment), now=moment)


def cmd_tomorrow() -> int:
    """Print tomorrow's position; open its lock window when it would lock.

    Returns:
        0 (a preview has no verdict to report), or 3 when no X server
        takes its window.
    """
    decision = decide_tomorrow()
    print(summary(decision))
    if not decision.locked:
        print("no lock tomorrow, so there is no window to show")
        return EXIT_OK
    if no_display("tomorrow's preview"):
        return EXIT_NO_X

    client = build_client()
    probe = fetch_recent_ac(client.post, client.username)
    ledger = load_ledger(LEDGER_FILE)
    # Cache-only, as for --status: verifying the list live is ~14 throttled
    # requests (~7 s) before the window, for a list that is only hints.
    pool = resolve_pool(
        None,
        POOL_CACHE_FILE,
        now=datetime.now().astimezone().timestamp(),
        solved=SolvedKnowledge(
            auth=client.auth,
            slugs=solved_slugs(ledger)
            | frozenset(item.title_slug for item in probe.submissions),
            ledger=ledger,
        ),
    )
    guard = TomorrowGuard(
        demo_mode=True,
        deps=GuardDeps(
            ledger_path=LEDGER_FILE,
            escape_path=DEMO_ESCAPE_HISTORY_FILE,
            post=client.post,
            username=client.username,
            auth=client.auth,
            pool=pool,
            probe=probe,
            write_ledger=False,
            seams=GuardSeams(
                incident_path=DEMO_NETWORK_INCIDENTS_FILE,
                now=tomorrow_now,
                phase=unit_view(LEDGER_FILE, today=tomorrow),
                preview=True,
            ),
        ),
    )
    guard.run()
    print(summary(decide_tomorrow()))
    return EXIT_OK
