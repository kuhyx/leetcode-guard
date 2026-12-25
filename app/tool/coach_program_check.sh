#!/bin/bash
# Compare the compiled coach program with the Python modules, case by case:
# stdout, stderr, exit code and the files written. One line per case.
#
# Usage: app/tool/coach_program_check.sh [-v] [name-filter]
#   -v            print both sides of every case that is not SAME
#   SWITCH_DIR    the worktree with coach/ (the data) and the run wrapper
#   COACH_PY_SRC  the folder that holds the Python package leetcode_coach
#
# Nothing real is reachable: the cases run in a new network namespace that has
# only its own loopback, with a temporary HOME and a fake `claude`. Both sides
# use a copy of the Python package as the skill folder, so `toolbox add` never
# writes a real toolbox.json.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
switch="${SWITCH_DIR:-$root}"
py_src="${COACH_PY_SRC:-$HOME/src/utils/leetcode_coach}"
work="$(mktemp -d /tmp/coach-check.XXXXXX)"
trap 'rm -rf -- "$work"' EXIT

# The layout of scripts/build_dart.sh, with the coach's program only.
copy="$work/copy"
(cd "$root/app" && rm -rf build/coach_check &&
    dart build cli -t bin/leetcode_coach.dart -o build/coach_check >&2)
mkdir -p "$copy/bin" "$copy/cli" "$copy/share"
cp -R "$root/app/build/coach_check/bundle/." "$copy/cli/"
cp "$root"/leetcode_guard/{curriculum,delayed_checks}.json \
    "$switch"/coach/{toolbox,answer_key,clusters}.json "$switch"/coach/*.md \
    "$copy/share/"
cp -R "$switch/coach/skeletons" "$copy/share/"
install -m 755 "$switch/scripts/leetcode_coach_run.sh" "$copy/bin/leetcode-coach"

unshare -rn sh -c 'ip link set lo up && exec python3 - "$@"' sh \
    "$work" "$root" "$py_src" "$(python3 -m site --user-base)" "$@" <<'EOF'
import datetime, json, os, re, shutil, signal, sqlite3, subprocess, sys, tempfile
import time, urllib.request, zipfile
from pathlib import Path

work, root, py_src, userbase = (Path(a) for a in sys.argv[1:5])
verbose = "-v" in sys.argv[5:]
only = [a for a in sys.argv[5:] if a != "-v"]
home, pkg = work / "home", work / "pkg"
skill = pkg / "leetcode_coach"
program = str(work / "copy/bin/leetcode-coach")
PORT = 18931
TODAY = datetime.date.today().isoformat()
MODULES = {"repl": "leetcode_repl", "relay": "relay", "stop-gate": "stop_gate",
           "fetch": "fetch_problem", "history": "history", "cards": "make_cards",
           "toolbox": "toolbox_cards", "review": "review_cli", "eval": "eval_local"}

fake = work / "claude"
fake.write_text("""#!/usr/bin/python3
import json, os, sys
with open(os.path.join(os.environ["HOME"], "claude-calls.jsonl"), "a") as out:
    out.write(json.dumps({"argv": sys.argv[1:],
        "log": os.environ.get("LEETCODE_COACH_LOG"),
        "cluster": os.environ.get("LEETCODE_COACH_CLUSTER")}) + "\\n")
print(json.dumps({"type": "result", "session_id": "s1",
                  "result": "What must the output be?\\n<!-- rung:H1 -->"}))
""")
fake.chmod(0o755)

ENV = {"HOME": str(home), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "TZ": "UTC",
       "PYTHONPATH": f"{pkg}:{root}", "PYTHONUSERBASE": str(userbase),
       "PYTHONDONTWRITEBYTECODE": "1", "LEETCODE_CLAUDE_BIN": str(fake),
       "LEETCODE_COACH_RELAY_PORT": str(PORT),
       "LEETCODE_COACH_RTDB_URL": "http://127.0.0.1:1",
       "LEETCODE_COACH_CARDS_DRY_RUN": "1", "COLUMNS": "80"}


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text if isinstance(text, str) else json.dumps(text), "utf-8")


def reset():
    """The same pristine HOME and skill folder for each side."""
    for folder in (home, pkg):
        shutil.rmtree(folder, ignore_errors=True)
    shutil.copytree(py_src / "leetcode_coach", skill,
                    ignore=shutil.ignore_patterns("__pycache__", "tests"))
    (home / ".claude/skills").mkdir(parents=True)
    (home / ".claude/skills/leetcode").symlink_to(skill)
    rows = [{"status": "Accepted" if n % 3 else "Wrong Answer", "lang": "javascript",
             "timestamp": 1790000000 + n * 3600, "runtime": f"{n} ms",
             "code": "x" * (1600 if n == 13 else 5)} for n in range(14)]
    rows.append({"status": "Runtime Error", "timestamp": "bad"})
    mirror = home / ".local/share/leetcode_guard/history"
    write(mirror / "two-sum.json", {"submissions": rows})
    write(mirror / "broken.json", "{not json")
    events = [{"event": "session_start", "ts": "2026-12-20T10:00:00+00:00"},
              {"event": "req", "ts": "2026-12-20T10:01:00+00:00", "ok": True},
              {"event": "code", "ts": "2026-12-20T10:05:00+00:00"},
              {"event": "rung", "ts": "2026-12-20T10:06:00+00:00", "rung": "H2"}]
    write(home / ".local/share/leetcode-coach/sessions/2026-12-20-missing-number.jsonl",
          "".join(json.dumps(e) + "\n" for e in events))


def snapshot():
    """Every file that the two sides may have written, in a comparable form."""
    found = {}
    base = {p.name for p in (py_src / "leetcode_coach").iterdir()}
    for top in (home, pkg):
        for path in sorted(top.rglob("*")):
            if path.is_dir() or path.is_symlink() or "__pycache__" in path.parts:
                continue
            if path.parent == skill and path.name in base and path.name != "toolbox.json":
                continue
            if path.suffix == ".apkg":
                with tempfile.TemporaryDirectory() as tmp:
                    zipfile.ZipFile(path).extract("collection.anki2", tmp)
                    db = sqlite3.connect(f"{tmp}/collection.anki2")
                    text = repr(sorted(db.execute("select flds, tags from notes")))
                    db.close()
            else:
                text = path.read_bytes().decode("utf-8", "replace")
            found[norm(str(path.relative_to(work)))] = norm(text)
    return found


def norm(text):
    """Times of the run are the only thing allowed to differ."""
    text = re.sub(r"\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:?\d\d)?",
                  lambda m: m[0] if m[0].startswith("2026-12-20") else "<time>", text)
    text = text.replace(TODAY, "<today>")
    text = re.sub(r'("(?:at|ts|now|updated_at|beat|started)":\s*)\d{9,}(\.\d+)?',
                  r"\1<time>", text)
    return re.sub(r"eval-\d{8}-\d{6}", "eval-<time>", text)


def command(side, name, args):
    if side == "py":
        head = ["/usr/bin/python3", "-m", f"leetcode_coach.{MODULES[name]}"]
    else:
        head = [program, name]
    return head + args


def run(side, name, args, stdin="", env=None, setup=None):
    reset()
    if setup:
        setup()
    try:
        done = subprocess.run(command(side, name, args), input=stdin.encode(),
                              capture_output=True, env={**ENV, **(env or {})},
                              cwd=home, timeout=40)
        code, out, err = done.returncode, done.stdout, done.stderr
    except subprocess.TimeoutExpired as late:
        code, out, err = "timeout", late.stdout or b"", late.stderr or b""
    return {"exit": code, "stdout": norm(out.decode("utf-8", "replace")),
            "stderr": norm(err.decode("utf-8", "replace")), "files": snapshot()}


results = []


def report(name, py, dart, note=""):
    wrong = [key for key in py if py[key] != dart[key]]
    if not wrong:
        verdict = "SAME"
    elif (set(wrong) <= {"stdout", "stderr"} and
          all(py[k].startswith("usage:") and dart[k].startswith("usage:") for k in wrong)):
        verdict = "USAGE-LAYOUT"
    else:
        verdict = "DIFF " + ",".join(wrong)
    results.append(verdict.split()[0])
    print(f"{verdict:<26} exit {py['exit']}/{dart['exit']}  {name} {note}".rstrip())
    if verbose and verdict != "SAME":
        for key in wrong:
            a, b = py[key], dart[key]
            if key == "files":
                names = [n for n in sorted({*a, *b}) if a.get(n) != b.get(n)]
                a, b = {n: a.get(n) for n in names}, {n: b.get(n) for n in names}
            a, b = str(a), str(b)
            at = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            lo = max(0, at - 80)
            print(f"  {key} py  : {a[lo:at + 220]!r}\n  {key} dart: {b[lo:at + 220]!r}")


def case(title, name, args, **how):
    if only and not any(word in title for word in only):
        return
    report(title, run("py", name, args, **how), run("dart", name, args, **how))


def chain(title, steps, env=None, setup=None):
    """Several commands in one HOME; every step is compared."""
    if only and not any(word in title for word in only):
        return
    sides = {}
    for side in ("py", "dart"):
        reset()
        if setup:
            setup()
        seen = sides[side] = []
        for name, args, stdin in steps:
            done = subprocess.run(command(side, name, args), input=stdin.encode(),
                                  capture_output=True, env={**ENV, **(env or {})},
                                  cwd=home, timeout=40)
            seen.append({"exit": done.returncode, "stdout": norm(done.stdout.decode()),
                         "stderr": norm(done.stderr.decode()), "files": snapshot()})
    for n, (py, dart) in enumerate(zip(sides["py"], sides["dart"]), 1):
        report(f"{title} step {n}: {steps[n - 1][0]} {steps[n - 1][1][:1]}", py, dart)


reset()
where = subprocess.run(["/usr/bin/python3", "-c", "import leetcode_coach as c;print(c.__file__)"],
                       env=ENV, cwd=home, capture_output=True, text=True, check=True).stdout
if not where.startswith(str(skill)):
    sys.exit(f"Python would run {where.strip()}, not the copy: stop")

# Every subcommand with --help and bad arguments.
for sub in MODULES:
    if sub == "relay":
        continue
    stdin = "{}" if sub == "stop-gate" else ""
    case(f"{sub} --help", sub, ["--help"], stdin=stdin)
    case(f"{sub} no-args", sub, [], stdin=stdin)
    case(f"{sub} bad-args", sub, ["--bogus", "x"], stdin=stdin)
case("repl -h", "repl", ["-h"])
case("repl report", "repl", ["report"])
case("repl report extra", "repl", ["report", "nope"])
case("repl due dry-run", "repl", ["due", "--dry-run"])
case("repl --cluster missing-value", "repl", ["--cluster"])
case("repl --cluster unknown", "repl", ["--cluster", "nope", "--dry-run"])
case("repl --retest dry-run", "repl", ["--retest", "missing-number", "--dry-run"])
case("repl --retest bad", "repl", ["--retest", "Bad Slug", "--dry-run"])

# The REPL with the fake claude: a refused block, an accepted list, code.
block = ("function missingNumber(nums) { return 0; }\n\n"
         "req: input is an array of n distinct numbers from 0..n; output the missing one\n\n"
         "quit\n\n")
case("repl claude empty-stdin", "repl", ["missing-number"])
case("repl claude session", "repl", ["missing-number", "stuck"], stdin=block)
case("repl claude reveal", "repl", ["missing-number"], stdin="reveal\n\nquit\n\n")
case("repl claude cluster-run", "repl", ["--retest", "missing-number"], stdin="quit\n\n")
case("repl local no-ollama", "repl", ["--local", "missing-number"], stdin="hi\n\nquit\n\n")


def prompt_shows(side):
    """`you> ` must reach a pipe before anything is written to stdin."""
    reset()
    child = subprocess.Popen(command(side, "repl", ["missing-number"]), env=ENV, cwd=home,
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL)
    seen, end = b"", time.time() + 20
    os.set_blocking(child.stdout.fileno(), False)
    while b"you> " not in seen and time.time() < end:
        seen += child.stdout.read() or b""
        time.sleep(0.05)
    shown = b"you> " in seen
    child.stdin.close()
    child.wait(20)
    return {"exit": child.returncode, "stdout": f"prompt before stdin: {shown}"}


if not only or any(word in "repl prompt piped" for word in only):
    py, dart = prompt_shows("py"), prompt_shows("dart")
    report("repl prompt piped", py, dart, f"({dart['stdout']})")

# The Stop gate.
LOAD = {"type": "user", "message": {"content":
        "<command-message>leetcode</command-message>\n<command-name>/leetcode</command-name>"}}
STARTER = {"type": "user", "message": {"content":
           "## Starter code\nfunction sortPeople(names, heights) {"}}
BAD = "Fix: `return names.map((n, i) => [n, heights[i]]).sort((a, b) => b[1] - a[1]);`"
entry = json.loads((py_src / "leetcode_coach/toolbox.json").read_text())["entries"][0]["name"]


def said(text):
    return {"type": "user", "message": {"content": text}}


def loaded(base):
    return said([{"type": "text", "text": f"Base directory for this skill: {base}\n\n# x"}])


def event(entries, reply):
    def setup():
        write(home / "t.jsonl", "".join(json.dumps(e, separators=(",", ":")) + "\n"
                                        for e in entries))
    stdin = json.dumps({"session_id": "s", "prompt_id": "p", "last_assistant_message": reply,
                        "transcript_path": str(home / "t.jsonl")})
    return {"stdin": stdin, "setup": setup}


case("stop-gate {}", "stop-gate", [], stdin="{}")
case("stop-gate not-json", "stop-gate", [], stdin="nope")
case("stop-gate no-transcript", "stop-gate", [], stdin='{"transcript_path":"/nope"}')
case("stop-gate refused slash", "stop-gate", [], **event([LOAD, STARTER], BAD))
case("stop-gate refused skill-link", "stop-gate", [],
     **event([loaded(home / ".claude/skills/leetcode"), STARTER], BAD))
case("stop-gate refused skill-folder", "stop-gate", [], **event([loaded(skill), STARTER], BAD))
case("stop-gate allowed", "stop-gate", [], **event([LOAD, STARTER], "What is `names`?"))
case("stop-gate reveal", "stop-gate", [], **event([LOAD, STARTER, said("reveal")], BAD))
case("stop-gate not-armed", "stop-gate", [], **event([STARTER], BAD))
case("stop-gate leak", "stop-gate", [], **event([LOAD], f"Think about {entry}."))
again = event([LOAD, STARTER], BAD)
chain("stop-gate cap", [("stop-gate", [], again["stdin"])] * 3, setup=again["setup"])

case("fetch bad-slug", "fetch", ["Not A Slug"])
case("fetch no-network", "fetch", ["two-sum"])
case("fetch --lang missing", "fetch", ["two-sum", "--lang"])

case("history fixture", "history", ["two-sum"])
case("history url", "history", ["https://leetcode.com/problems/two-sum/description/"])
case("history none", "history", ["add-two-numbers"])
case("history broken", "history", ["broken"])
case("history bad", "history", ["Bad Slug"])

CARDS = json.dumps({"slug": "two-sum", "cards": [
    {"front": "Need the index of a value seen before: which structure?",
     "back": "a hash map from value to index"}]})
case("cards dry-run", "cards", ["--dry-run", "-"], stdin=CARDS)
case("cards offline", "cards", ["-"], stdin=CARDS)
case("cards replace offline", "cards", ["--replace", "-"], stdin=CARDS)
case("cards two flags", "cards", ["--replace", "--dry-run", "-"], stdin=CARDS)
case("cards rejected", "cards", ["-"], stdin='{"slug":"Bad Slug","cards":[{"front":""}]}')
case("cards empty", "cards", ["-"], stdin="{}")
case("cards not-json", "cards", ["-"], stdin="nope")
case("cards no-file", "cards", ["/nope.json"])

case("toolbox cards unknown", "toolbox", ["cards", "no such entry"])
case("toolbox cards known", "toolbox", ["cards", entry])
case("toolbox cards --help", "toolbox", ["cards", "--help"])
case("toolbox add --help", "toolbox", ["add", "--help"])
case("toolbox add no-property", "toolbox", ["add", "Zeta trick"])
case("toolbox add unknown-property", "toolbox", ["add", "Zeta trick", "--property", "nope"])
case("toolbox add bad-define", "toolbox",
     ["add", "Zeta trick", "--property", "p", "--define", "p"])
add = ["add", "Zeta trick", "--alias", "zeta", "--property", "zeta-shaped",
       "--define", "zeta-shaped=the input looks like a zeta"]
chain("toolbox add", [("toolbox", add, ""), ("toolbox", ["cards", "Zeta trick"], ""),
                      ("toolbox", add, "")])

case("review review-list", "review", ["review-list"])
case("review finish --help", "review", ["review-finish", "--help"])
case("review finish no-cause", "review", ["review-finish", "two-sum"])
case("review finish bad-cause", "review", ["review-finish", "two-sum", "--cause", "no"])
case("review finish not-flagged", "review",
     ["review-finish", "two-sum", "--cause", "careless"])
case("review skeleton bad-slug", "review", ["skeleton-open", "Bad Slug", "x"])
case("review skeleton bad-unit", "review", ["skeleton-open", "two-sum", "No Unit"])
sheet = sorted((work / "copy/share/skeletons").glob("*.md"))[0].stem
case("review skeleton no-code", "review", ["skeleton-open", "two-sum", sheet])
case("review skeleton open", "review", ["skeleton-open", "missing-number", sheet])


def relay(side):
    """Start it, ask for the heartbeat and the state, SIGTERM, wait 5 s."""
    reset()
    with open(work / "relay.err", "wb") as err:
        child = subprocess.Popen(command(side, "relay", []), env=ENV, cwd=home,
                                 stdin=subprocess.DEVNULL, stdout=err, stderr=err)
        got, end = {}, time.time() + 30
        while time.time() < end and child.poll() is None:
            try:
                for path in ("heartbeat", "state"):
                    url = f"http://127.0.0.1:{PORT}/coach/{path}"
                    with urllib.request.urlopen(url, timeout=5) as answer:
                        got[path] = f"{answer.status} {answer.read().decode()}"
                break
            except OSError:
                time.sleep(0.2)
        child.send_signal(signal.SIGTERM)
        try:
            code = child.wait(5)
        except subprocess.TimeoutExpired:
            child.kill()
            code = "no exit in 5 s"
    log = (work / "relay.err").read_text("utf-8", "replace")
    return {"exit": code, "heartbeat": norm(got.get("heartbeat", "none")),
            "state": norm(got.get("state", "none")), "log": norm(log), "files": snapshot()}


if not only or any(word in "relay sigterm" for word in only):
    py, dart = relay("py"), relay("dart")
    # Python's log format puts "LEVEL name: " before the same message, and the
    # phone path's threads interleave at random.
    if verbose:
        print(f"  relay log py:\n{py['log']}  relay log dart:\n{dart['log']}")
    py["log"] = re.sub(r"(?m)^(INFO|WARNING|ERROR) [\w.]+: ", "", py["log"])
    for side in (py, dart):
        side["log"] = "".join(sorted(side["log"].splitlines(True)))
    report("relay start, heartbeat, state, SIGTERM", py, dart,
           f"(heartbeat {dart['heartbeat'][:3]})")

case("eval run (no Ollama, no network)", "eval", [])

print(f"{len(results)} cases: {results.count('SAME')} SAME, "
      f"{results.count('USAGE-LAYOUT')} USAGE-LAYOUT, {results.count('DIFF')} DIFF")
sys.exit(1 if results.count("DIFF") else 0)
EOF
