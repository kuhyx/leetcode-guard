# live check — leetcode-guard slow-nolimit-coverage

- [x] C1: the exact no-limit gate step `python3 -m pytest -q --cov --cov-branch --cov-report=xml` runs in parallel via xdist (`-n auto --dist worksteal` in `[tool.pytest.ini_options]addopts`, pyproject.toml). Timed on 16 cores: **21.46 s** wall, exit 0, 2389 passed (earlier runs: 21.97 s, 22.94 s). Under the 60 s limit. Serial CPU time was ~96-108 s, which matches the original timeout.
- [ ] Stretch goal, under 1 s: not met. The suite is ~90 s of CPU (collection alone 3.0 s), so 1 s needs test skipping (testmon-style selection or a result cache). That would weaken the gate, so it was not done.
