# This file shows the coach log and its tests

You find the main text in `DOCS-coach-relay.md`.
This file holds parts 4 to 8.
You change the text first.
Then you change the code.

## Part 4 caps the size of each text

You find each cap in `relay_protocol.dart`.

```
text, answer, code, reply   8192 bytes of UTF-8
picks                       30 names, 64 characters each
req                         16 KiB
slug                        [a-z0-9]+(-[a-z0-9]+)*, 100 characters
unknown field               dropped
unknown kind                bad_request, never run
bad rid                     no result
```

**The coach never writes the ledger.**
You find the test in `display_only_test.dart`.
A second test checks the guard files after a full session.
The program starts only `claude` and `node`.

**The PC page calls `127.0.0.1:8777`.**
The program blocks each other `Host`.
A POST needs `application/json`.

The phone needs the `kSyncUid` key.
The program keeps its own key file:

```
~/.config/leetcode_coach_relay/firebase_auth.json
```

## Part 5 shows the log

You find the log in `<date>-<slug>.jsonl`.
One file can hold two or more sessions.
The code in `relay_session.dart` writes these events:

```
session_start  source "app", transport desktop|phone, dev, slug, at
grade          step 1-5, grade pass|partial|fail, attempt, forced, via, feedback
chat           role kuhy|coach, kind chat|hint|reveal, text, via (a phone turn)
session_end    reason done|reveal|ended
```

Each event has a `sid`.
These old events have no `sid`:

```
req, req_check, code, rung, reveal, postmortem
```

The `coach` part of the state file shows the last session:

```
grades    {constraint, requirements, toolbox, postmortem}
          each {grade, attempts, forced, via} or null
accepted  step 4 passed, or null
```

## Part 6 shows the unit

You find the unit in `leetcode-coach-relay.service`.
It starts the Dart program `leetcode-coach relay`.

You run `install.sh`.
It builds the Dart program.
Then it starts the unit again.
The file `~/.local/share/leetcode-coach/relay/live.json` names the live session.
After a new start the program reads the log again.

## Part 7 shows the names that a test can set

```
LEETCODE_CLAUDE_BIN  LEETCODE_NODE_BIN  LEETCODE_COACH_RTDB_URL
LEETCODE_COACH_RELAY_PORT  LEETCODE_COACH_RELAY_DIR
LEETCODE_COACH_CARDS_DRY_RUN=1
```

## Part 8 shows what the tutor does not do

- The PC page calls `HTTP` and needs no Google key.
- The program runs one request at a time.
- It keeps five more requests in a line.
- The app asks the program for news.
- The app drops the PC after 2 minutes with no `beat`.
- The program sends `bad_request` for a kind that it does not know.
