/// What argparse prints for `--help` and above an error (`_cli_args.py`), at
/// its 80-column default: the services have no terminal.
library;

/// The usage block.
const String cliUsage = '''
usage: leetcode-guard [-h] [--production] [--evening] [--probe] [--status]
                      [--by DD.MM.YYYY] [--price N] [--goal DIFFICULTY=N]
                      [--check] [--cache-statements] [--backfill-difficulty]
                      [--max-fetch MAX_FETCH] [--login] [--sync]
                      [--push-snapshot] [--flagged] [--json]
                      [--postmortem-dry-run UNIT] [--repair-review-clear]
                      [--tomorrow] [--verbose]
''';

/// The whole `--help` text.
const String cliHelp = '''
usage: leetcode-guard [-h] [--production] [--evening] [--probe] [--status]
                      [--by DD.MM.YYYY] [--price N] [--goal DIFFICULTY=N]
                      [--check] [--cache-statements] [--backfill-difficulty]
                      [--max-fetch MAX_FETCH] [--login] [--sync]
                      [--push-snapshot] [--flagged] [--json]
                      [--postmortem-dry-run UNIT] [--repair-review-clear]
                      [--tomorrow] [--verbose]

Lock the PC until a LeetCode problem is solved.

options:
  -h, --help            show this help message and exit
  --production          Arm for real: global input grab, VT switching
                        disabled, real ledger.
  --evening             With --production: one rung of the evening chain.
                        Exits 0 at once when today's leetcode charge is paid;
                        else locks until it lands. Exit 10 = evening ended
                        from the window, 3 = no X server.
  --probe               Print live LeetCode data and exit. Opens no window;
                        refreshes the pool cache.
  --status              Print the ledger position from disk. No network, no
                        window, no writes.
  --by DD.MM.YYYY       With --status: also fetch the profile's solved counts
                        and project how many problems you will have by that
                        date if every gated day is fed and the debt is
                        cleared. The one network call --status makes.
  --price N             With --status: project at this Tue-Thu base price
                        instead of the live one (Mon/Fri/Sat/Sun cost twice
                        it). Implies --by end of year.
  --goal DIFFICULTY=N   With --status: an absolute solved-count target, e.g.
                        Easy=837; repeatable. Prints when the price reaches it
                        and the smallest price that lands it on the --by date.
                        Implies --by end of year.
  --check               Print today's full decision trace against live
                        LeetCode data. Opens no window and writes nothing --
                        the dry run.
  --cache-statements    Mirror the top suggestions' problem text for offline
                        reading. One request per problem, so run it rarely.
  --backfill-difficulty
                        Write signed difficulty rows for every solved problem
                        that lacks one (pool cache first, then LeetCode,
                        politely). Credits are priced Easy 1 / Medium 2 / Hard
                        4; unknown counts as Easy.
  --max-fetch MAX_FETCH
                        Network lookups per --backfill-difficulty run (default
                        25).
  --login               Store LeetCode cookies, read from stdin and saved only
                        if a live query proves they work. Re-run when the
                        session expires.
  --sync                Push the ledger to the sync repo and merge other
                        devices in.
  --push-snapshot       Publish the status app's snapshot to Firebase once and
                        print the outcome. Display only: refreshes the profile
                        mirror at most every 15 min, never touches the ledger.
  --flagged             List solves that took over 20 min of active time
                        although their theory was taught, then a summary.
                        Read-only, no network.
  --json                With --flagged: print the whole report as one JSON
                        document.
  --postmortem-dry-run UNIT
                        Run the tutor's post-mortem of UNIT on its solves so
                        far, writing no card: prints the report, or 'pending'
                        (exit 75): call again.
  --repair-review-clear
                        Mint the missed 2026-11-24 review-clear credit once,
                        on signed evidence.
  --tomorrow            Open tomorrow's lock window now, over the real ledger:
                        its price, unit, list and due cards. Closable; writes
                        nothing.
  --verbose             Log at DEBUG.

Created by kuhy https://kuhy.duckdns.org
''';
