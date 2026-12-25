# Dart runs LeetCode Guard

Dart runs the lock, the web server, the commands and the coach.
The `systemd` units start a built copy in `~/.local/lib/leetcode-guard/current`.
We took out the old Python program.
The tray and the script tests still use Python.

| Part | Job | State |
| --- | --- | --- |
| 0 | Ledger, price, debt, off days | Dart runs it |
| 1 | Study, theory, tutor files | Dart runs it |
| 2 | LeetCode client | Dart runs it |
| 3 | Web server | Dart runs it |
| 4 | Command line, harvest, `MCP` server | Dart runs it |
| 5 | Lock window | Dart runs it |
| 6 | Coach | Dart runs it |
| 7 | Delete the Python | done |

You find the code in `app/lib/guard/`.
You find the tests in `app/test/guard/`.
This code does not use Flutter.
Dart writes the same files as Python did.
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

## You ask the real LeetCode

This script asks LeetCode and checks the shape of what it sends:

```bash
scripts/leetcode_shapes.sh
```
