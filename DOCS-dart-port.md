# We move LeetCode Guard to Dart

I want the full app in Dart.
The work has parts.
Python runs a part until Dart does the same thing.
Then we switch that part to Dart.

| Part | Job | State |
| --- | --- | --- |
| 0 | Ledger, price, debt, off days | Dart has it, Python runs it |
| 1 | Study, theory, tutor files | Dart has it, Python runs it |
| 2 | LeetCode client | not yet |
| 3 | Web server | not yet |
| 4 | Command line | not yet |
| 5 | Lock window | not yet |
| 6 | Switch, then delete the Python | not yet |

You find the code in `app/lib/guard/`.
You find the tests in `app/test/guard/`.
This code does not use Flutter.
Dart writes the same files as Python.
Dart reads the free days and the sick days.
Dart does not write them.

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
This command checks the real files on your PC:

```bash
PYTHONPATH=. python3 scripts/dart_parity.py --live
```

It only reads your files.
