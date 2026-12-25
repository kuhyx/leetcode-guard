# Dart runs LeetCode Guard

Dart runs the lock, the web server, the commands and the coach.
The `systemd` units start a built copy in `~/.local/lib/leetcode-guard/current`.
`focus_project` still reads the ledger through the old package.
So we keep the old package on the PC until `focus_project` moves too.

| Part | Job | State |
| --- | --- | --- |
| 0 | Ledger, price, debt, off days | Dart runs it |
| 1 | Study, theory, tutor files | Dart runs it |
| 2 | LeetCode client | Dart runs it |
| 3 | Web server | Dart runs it |
| 4 | Command line, harvest, `MCP` server | Dart runs it |
| 5 | Lock window | Dart runs it |
| 6 | Coach | Dart runs it |
| 7 | Delete the Python | not yet |

You find the code in `app/lib/guard/`.
You find the tests in `app/test/guard/`.
This code does not use Flutter.
Dart writes the same files as Python.
Dart reads the free days and the sick days.
Dart does not write them.

## You build the live copy

```bash
scripts/build_dart.sh
```

It does nothing when the files did not change.
A lock that is up keeps its own copy.
This command then checks a real lock on a fake screen:

```bash
scripts/verify_dart_lock.sh
```

## You run the tests

```bash
cd app; dart test test/guard
```

## You check that Dart does what Python does

This command saves what Python says:

```bash
PYTHONPATH=. python3 scripts/dart_parity.py
```

You run it when you change a rule in Python.
You then change the Dart code too.
You skip this for the night lock when LeetCode is down.
Python ends the day at once.
Dart ends the day when the lock ends.
This command checks the real files on your PC:

```bash
PYTHONPATH=. python3 scripts/dart_parity.py --live
```

It only reads your files.
