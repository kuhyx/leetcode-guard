# leetcode-guard integrity

Ledger entries are HMAC-signed against `/etc/workout-locker/hmac.key`, shared
with the sibling lockers.

* A credit whose signature does not verify is **kept on disk and refused** —
  hand-editing the JSON cannot buy a day.
* A *charge* whose signature does not verify still counts — discarding one
  would refund a day.
* This PC may lose the right to read the key.
  Then it still counts its own `credit` rows.
  It writes a loud line to the log each time.
  It does not `sync` then.
  It can check no row and sign no row.
  Else one `chmod` would brick the PC.
* Each PC has its own key.
  So a seal from one PC fails the check on the next PC.
  A `sync` may bring a row from the next PC.
  Then this PC puts its own seal on it (`sync_records.dart`).
  The rows take a path that this PC can trust.
  The shared `crdt-sync` password seals each row on that path.
  A PC with no such password gets no row.
  It sends no row.
  This PC sends out just the rows that pass its own check.
  So this PC sends out no row that you edit by hand.
  Up to 2026-12-23 this PC kept such a row but did not count it.
  So a new PC held no `credit` that the first PC had earned.

**Honest scope:** the key is world-readable, so this is tamper-*evident*, not
tamper-*proof*. It stops casual editing and leaves a record; it does not stop
someone who reads the key.

The gate also refuses to honour an existing charge when the system clock has
moved backwards past a settled day — otherwise setting the date back would be
the cheapest bypass of all.
