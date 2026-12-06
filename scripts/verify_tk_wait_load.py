#!/usr/bin/env python3
r"""Measure the longest Tk-loop wait of a lock polling real data on a loaded host.

``perf.slow: slow wait: tk.mainloop`` (c890f31a) came back a third time on
2026-12-05 with swap off (``verify_stall_swap``) and the watch armed late
already fixed. The poll handler ran ~100 ms of CPU on the Tk thread every tick
(the 1.2 MB pool parsed twice, ~2,300 tutor-ledger HMACs re-verified, JSON
rewritten with fsync) and, with the host at load 29 on 16 cores, that stretched
to 1-2 s. This harness is the red/green check:

* a demo guard on Xvfb, polling every ``--poll-ms`` (production: 30 s), with a
  COPY of the real ledger, tutor ledger and pool cache (``HOME`` is redirected
  to a scratch dir; nothing real is written). The theory poll, which the demo
  skips, is switched on, as in the production lock;
* ``--hog-factor`` x the core count of CPU-bound processes, and ``--writers``
  fsync-ing disk writers, beside it. ``--cpus N`` pins lock and hogs to the
  first N CPUs (a small, saturated host on a big one); ``--nice N`` lowers this
  process's own
  priority once the hogs are up, so the lock gets the CPU share a starved
  service gets beside a build (the value that reproduces 1-2 s waits on the
  unfixed code is in ``live_check.md``);
* every ``root.after`` callback is timed, and a 100 ms tick measures how late
  it fires -- gatelock's stall watch, the thing the board reports.

    xvfb-run -a -s "-screen 0 1600x1200x24" python3 scripts/verify_tk_wait_load.py

Prints ``max_wait_s=<seconds>`` and the slowest callbacks; exits 1 at
``--budget`` (1.0) or more. ``--inject-stall S`` adds a callback sleeping S
seconds (to see the stall watch fire, with its stack and pressure lines).

``--inject-io-delay S`` stalls the disk as a loaded host does: every ``open``,
``os.fsync``, ``os.stat`` and ``os.replace``/``rename`` made **on the Tk thread**
once the main loop runs sleeps S seconds first. The Tk-thread call sites that hit
it are listed (``tk_io_calls=N``, one ``tk io`` line per site). A lock that does
no file I/O on the Tk thread in a poll lists none and keeps ``max_wait_s`` small
(c890f31a, fourth recurrence: the wait was the disk, not the CPU).
"""

from __future__ import annotations

import argparse
import cProfile
from dataclasses import replace
from datetime import date
import json
import logging
import multiprocessing
import os
from pathlib import Path
import shutil
import sys
import tempfile
import threading
import time
import tkinter
import traceback
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
"""Measure THIS checkout, not whichever ``leetcode_guard`` is installed."""

TICK_MS = 100
"""gatelock's ``STALL_TICK_MS``: the lateness it reports is measured on this."""
REAL_HOME = Path.home()
PROFILER: cProfile.Profile | None = None
"""Set by ``--profile``: collects the CPU of every ``drain`` (the poll handler)."""


class IoDelay:
    """Sleep ``seconds`` on every file call made by the Tk thread; log the sites."""

    def __init__(self, seconds: float) -> None:
        """Not armed until :meth:`arm` (the loop must be running)."""
        self.seconds = seconds
        self.armed = False
        self.sites: dict[str, int] = {}
        self.foreign: dict[str, int] = {}
        self._busy = False

    def _hit(self, op: str) -> None:
        """Delay and record one call, when it is the armed Tk thread's."""
        if not self.armed or self._busy:
            return
        if threading.current_thread() is not threading.main_thread():
            return
        self._busy = True  # the bookkeeping below opens files itself
        try:
            stack = traceback.extract_stack()
            frames = [f for f in stack if "/leetcode_guard/" in f.filename]
            if not frames:
                # gatelock's own Tk ticks (``StepBack``: the claims directory,
                # once a second) are not this repo's to change: counted, not
                # delayed, so the wait measured is the one this repo causes.
                near = stack[-3]
                key = f"{op} {Path(near.filename).name}:{near.name}"
                self.foreign[key] = self.foreign.get(key, 0) + 1
                return
            site = frames[-1]
            where = f"{Path(site.filename).name}:{site.lineno} {site.name}"
            # The callers up to the Tk callback say which tick work it was.
            chain = " < ".join(f.name for f in reversed(frames[:-1]))
            where += f"  [{chain[:110]}]" if chain else ""
            key = f"{op} {where}"
            self.sites[key] = self.sites.get(key, 0) + 1
            time.sleep(self.seconds)
        finally:
            self._busy = False

    def install(self) -> None:
        """Hook ``open``, ``os.replace``/``rename``, ``os.fsync`` and ``os.stat``."""

        def audit(event: str, _args: tuple[Any, ...]) -> None:
            if event in {"open", "os.rename"}:
                self._hit(event)

        sys.addaudithook(audit)
        for name in ("fsync", "stat"):
            original = getattr(os, name)

            def wrapped(
                *args: Any, _o: Any = original, _n: str = name, **kw: Any
            ) -> Any:
                self._hit(f"os.{_n}")
                return _o(*args, **kw)

            setattr(os, name, wrapped)


def _burn(stop: Any) -> None:
    """Spin until ``stop`` is set."""
    value = 0
    while not stop.is_set():
        value = (value * 31 + 7) % 1_000_003


def _write_disk(directory: str, stop: Any) -> None:
    """Fsync 4 MB files back to back until ``stop`` is set."""
    block = os.urandom(4 * 1024 * 1024)
    index = 0
    while not stop.is_set():
        path = Path(directory) / f"w{index % 4}.bin"
        with path.open("wb") as handle:
            handle.write(block)
            handle.flush()
            os.fsync(handle.fileno())
        index += 1


def _copy_data(home: Path) -> None:
    """Copy the real guard and tutor data under ``home`` (never the reverse)."""
    share = home / ".local" / "share"
    shutil.copytree(
        REAL_HOME / ".local/share/leetcode_guard",
        share / "leetcode_guard",
        ignore=shutil.ignore_patterns("*.lock", "*.tmp", "e2e", "history"),
    )
    tutor = share / "tutor"
    tutor.mkdir(parents=True)
    for name in (
        "ledger.json",
        "module_state.json",
        "review_due.json",
        "progress.json",
    ):
        source = REAL_HOME / ".local/share/tutor" / name
        if source.exists():
            shutil.copy2(source, tutor / name)


class Meter:
    """Tick lateness and per-callback durations, written by the Tk thread."""

    def __init__(self) -> None:
        """Start the clock."""
        self.last = time.monotonic()
        self.worst_s = 0.0
        self.ticks = 0
        self.slow: dict[str, float] = {}

    def tick(self) -> None:
        """Record how late this tick fired."""
        now = time.monotonic()
        self.worst_s = max(self.worst_s, now - self.last - TICK_MS / 1000)
        self.last = now
        self.ticks += 1

    def note(self, name: str, seconds: float) -> None:
        """Keep the slowest duration seen per callback name."""
        self.slow[name] = max(self.slow.get(name, 0.0), seconds)


def _timed(meter: Meter, root: Any) -> None:
    """Wrap ``root.after`` so every scheduled callback is timed by name."""
    original = root.after

    def after(ms: int, func: Any = None, *args: Any) -> Any:
        if func is None:
            return original(ms)
        name = getattr(func, "__qualname__", repr(func))

        def run(*inner: Any) -> Any:
            start = time.monotonic()
            if PROFILER is not None and name.endswith("drain"):
                PROFILER.enable()
            try:
                return func(*inner)
            finally:
                if PROFILER is not None and name.endswith("drain"):
                    PROFILER.disable()
                meter.note(name, time.monotonic() - start)

        return original(ms, run, *args)

    root.after = after


def _build(workdir: Path, poll_ms: int) -> Any:
    """A demo guard over the copied real ledger and pool, theory poll on."""
    # Imported here: ``HOME`` must be redirected before the package reads it.
    from leetcode_guard import _gate, _lock, _lock_poll
    from leetcode_guard._auth import AuthState
    from leetcode_guard._constants import DATA_DIR
    from leetcode_guard._leetcode import GraphQLResult
    from leetcode_guard._lock_deps import GuardDeps, GuardSeams
    from leetcode_guard._pool_cache import read_cache
    from leetcode_guard._pool_resolve import PoolResolution
    from leetcode_guard._submissions import ProbeStatus, SolveProbe

    _gate.GATE_START_DATE = date(2000, 1, 1)
    _lock.POLL_INTERVAL_MS_DEMO = poll_ms
    # The poll's disk work lives in ``_poll_worker`` since c890f31a's fourth fix;
    # on older code it was in ``_lock_poll``. Both layouts run under this harness.
    poll_home = _lock_poll
    if not hasattr(_lock_poll, "mint_theory"):
        from leetcode_guard import _poll_worker as poll_home
    real_mint = poll_home.mint_theory
    # The demo never polls theory (its ledger is thrown away); the production
    # lock does, and that is the work under test.
    poll_home.mint_theory = lambda ledger, deps, *, demo: real_mint(
        ledger, deps, demo=False
    )
    real_decide = _lock_poll.decide_today

    def decide_locked(*args: Any, **kwargs: Any) -> Any:
        """The real verdict, forced to locked: today's real ledger may be paid."""
        decision = real_decide(*args, **kwargs)
        return replace(
            decision,
            state=_gate.GateState.LOCKED_INSUFFICIENT,
            charge=None,
            needed=max(decision.needed, 1),
        )

    # An unlocked guard closes itself after ~3 s and never repaints, so it would
    # measure nothing: the lock under test is the locked one.
    _lock_poll.decide_today = decide_locked
    shutil.copy2(DATA_DIR / "ledger.json", workdir / "ledger.json")
    cached = read_cache(DATA_DIR / "pool_cache.json")
    problems = () if cached is None else cached.problems

    def post(_query: str, _variables: dict[str, Any]) -> Any:
        time.sleep(0.05)
        return GraphQLResult(data={"recentAcSubmissionList": []})

    return _lock.LeetcodeGuard(
        demo_mode=True,
        deps=GuardDeps(
            ledger_path=workdir / "ledger.json",
            escape_path=workdir / "escape.json",
            post=post,
            username="kuchy",
            auth=AuthState(cookies=None, note="signed out"),
            pool=PoolResolution(problems=problems, source="cache", notes=()),
            probe=SolveProbe(status=ProbeStatus.OK, submissions=(), reason="seed"),
            seams=GuardSeams(
                incident_path=workdir / "incidents.json",
                wait_turn=False,
            ),
        ),
    )


def _parse(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--seconds", type=float, default=300.0)
    parser.add_argument("--poll-ms", type=int, default=2000)
    parser.add_argument("--hog-factor", type=float, default=2.0)
    parser.add_argument("--writers", type=int, default=2)
    parser.add_argument("--budget", type=float, default=1.0)
    parser.add_argument("--cpus", type=int, default=0, help="pin to the first N CPUs")
    parser.add_argument("--nice", type=int, default=0)
    parser.add_argument("--profile", action="store_true", help="print drain CPU")
    parser.add_argument("--inject-stall", type=float, default=0.0)
    parser.add_argument("--inject-io-delay", type=float, default=0.0)
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """Run the guard under load and report; 0 when the worst wait is in budget."""
    global PROFILER
    logging.basicConfig(level=logging.WARNING, stream=sys.stdout, format="%(message)s")
    args = _parse(sys.argv[1:] if argv is None else argv)
    if args.profile:
        PROFILER = cProfile.Profile()
    scratch = Path(
        tempfile.mkdtemp(prefix="tkwait-", dir=REAL_HOME / "data/claude-scratch")
    )
    home = scratch / "home"
    _copy_data(home)
    os.environ["HOME"] = str(home)
    stop = multiprocessing.Event()
    if args.cpus:
        os.sched_setaffinity(0, range(args.cpus))  # hogs inherit it
    hogs = int(len(os.sched_getaffinity(0)) * args.hog_factor)
    load = [
        multiprocessing.Process(target=_burn, args=(stop,), daemon=True)
        for _ in range(hogs)
    ]
    load += [
        multiprocessing.Process(
            target=_write_disk, args=(str(scratch), stop), daemon=True
        )
        for _ in range(args.writers)
    ]
    guard = _build(scratch, args.poll_ms)
    meter = Meter()
    _timed(meter, guard.root)

    def tick() -> None:
        meter.tick()
        guard.root.after(TICK_MS, tick)

    for proc in load:
        proc.start()
    if args.nice:
        os.nice(args.nice)  # after the hogs forked: they stay at 0
    guard.root.after(TICK_MS, tick)
    io_delay = IoDelay(args.inject_io_delay)
    if args.inject_io_delay > 0:
        io_delay.install()
        guard.root.after(1000, lambda: setattr(io_delay, "armed", True))
    if args.inject_stall > 0:
        guard.root.after(3000, lambda: time.sleep(args.inject_stall))
    guard.root.after(int(args.seconds * 1000), guard.root.quit)
    # The same two stall watches the production lock runs (``LeetcodeGuard.run``):
    # gatelock's board report, spooled into the scratch dir, and the watchdog's
    # journal lines (Tk stack, pressure, loadavg). Both are sandboxed.
    from gatelock.error_report import Reporter

    from leetcode_guard._stall_watchdog import watching

    spool = scratch / "spool"
    reporter = Reporter(app="leetcode-guard", repo="leetcode-guard", spool=spool)
    try:
        with watching(guard.root, reporter):
            guard.root.mainloop()
    finally:
        io_delay.armed = False
        stop.set()
        guard.on_close()
        try:
            guard.root.destroy()
        except tkinter.TclError:  # on_close may have destroyed it already
            logging.getLogger(__name__).warning("root already destroyed by on_close")
        # The spool lives inside ``scratch``: count the reports before it goes.
        spooled = sorted(p for p in spool.rglob("*") if p.is_file())
        reports = [
            json.loads(line)
            for p in spooled
            for line in p.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        shutil.rmtree(scratch, ignore_errors=True)
    _say(f"board_reports={len(reports)}")
    for entry in reports:
        _say(
            f"  spooled kind={entry.get('kind')} op={entry.get('operation')} "
            f"durationMs={entry.get('durationMs')} waitId={entry.get('waitId')}"
        )
    slowest = sorted(meter.slow.items(), key=lambda item: -item[1])[:5]
    _say(f"ticks={meter.ticks} load_procs={len(load)} polls_every_ms={args.poll_ms}")
    for name, seconds in slowest:
        _say(f"  slowest callback {seconds * 1000:7.0f} ms  {name}")
    if PROFILER is not None:
        import pstats

        pstats.Stats(PROFILER, stream=sys.stdout).sort_stats("cumulative").print_stats(
            30
        )
    if args.inject_io_delay > 0:
        _say(f"tk_io_calls={sum(io_delay.sites.values())}")
        for site, count in sorted(io_delay.sites.items(), key=lambda i: -i[1]):
            _say(f"  tk io {count:4d}x  {site}")
        for site, count in sorted(io_delay.foreign.items(), key=lambda i: -i[1]):
            _say(f"  foreign tk io (not delayed) {count:4d}x  {site}")
    _say(f"max_wait_s={meter.worst_s:.3f}")
    return 0 if meter.worst_s < args.budget else 1


def _say(line: str) -> None:
    """Report one line (``sys.stdout``: ruff's T201 fixer deletes prints)."""
    sys.stdout.write(line + "\n")


if __name__ == "__main__":
    sys.exit(main())
