# plan — leetcode-guard slow-nolimit-coverage fix

## Problem
perf.slowstep fired: the no-limit gate step
`python3 -m pytest -q --cov --cov-branch --cov-report=xml` ran single-threaded
and exceeded 60 s with no activity (nolimit-coverage).

## Measurements (16 cores)
- Exact gate command, parallel (current): 21.46 s wall, exit 0, 2389 passed.
- Same suite without coverage, parallel: 18.6 s wall. Collection alone: 3.0 s.
- Total CPU across workers is ~96-108 s, so a single-threaded run needs about
  that long, which is consistent with the >60 s timeout.
- COVERAGE_CORE=sysmon: 21.1 s, no meaningful gain, not adopted.
- Slowest single tests (11.8 s, 6 s) run in ~0.5 s alone; their durations under
  xdist come from load/contention, not from their own work.

## Root cause
pytest ran without `-n auto --dist worksteal`, so the full suite (~2390 tests)
ran on one worker while coverage measurement was also active. pytest-xdist
3.8.0 is already a declared dependency but was not wired into addopts.

## Fix
Added `-n auto --dist worksteal` to `[tool.pytest.ini_options]addopts` in
`pyproject.toml`, as the reverted commit a53f4f5 did. Every pytest invocation,
including the exact no-limit gate command, is now parallelized via xdist
workstealing. No test was changed or skipped.

## Not achieved: under 1 s
The full suite is ~90 s of CPU. Even perfectly parallel on 16 cores it cannot
finish in 1 s, so the sub-1 s target would need skipping tests (testmon-style
selection or a result cache). That would weaken what the gate verifies, so it
was not done. The fix meets the error's stated bar (under 60 s) with ~2.8x margin.

## Scope
`requirements.txt` bumps coverage 7.17.5 -> 7.18.0 and pylint 4.1.4 -> 4.1.5.
They are required: the repo's pre-commit `dependency-freshness` hook fails when
a pin is behind latest stable. `coverage.xml` is a generated artifact and was
not committed with a fresh regeneration.

## Criteria
- C1: the gate step finishes under 60 s (timed, written to live_check.md).
  No phone needed; pure Python perf fix, no pixel criteria.
