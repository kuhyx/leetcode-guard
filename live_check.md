# live check — leetcode-guard c890f31a (`perf.slow: slow wait: tk.mainloop`)

Harness: `xvfb-run -a -s "-screen 0 1600x1200x24" python3 scripts/verify_tk_wait_load.py --seconds 120 --cpus 2 --hog-factor 8`
(copy of the real ledger/tutor/pool, locked verdict forced, 16 CPU hogs + 2 fsync writers on 2 CPUs; prints `max_wait_s=<seconds>`, exits 1 at 1.0 s).

- [x] C1 red baseline (unfixed code, `--cpus 2`, default hogs): `max_wait_s=1.107`, `SolvePoller.drain` 1172 ms.
- [x] C2 harness: no teardown TclError; forces a locked verdict so the poll really repaints; measures THIS checkout.
- [x] C3 green: memoised pool/tutor/ledger verdicts and the poll split in two Tk callbacks (`deliver_poll_result`): `max_wait_s=0.561` and 0.614 on a second run (before the split, same harness: 0.744 and 0.953).
- [x] C4 full suite: 2464 passed.
- [ ] C5 shipped and deployed; the c890f31a signature stays absent from phone errors (only checkable after ship).
