#!/usr/bin/env python3
"""Does the extra tab open only its own sites? With the real browser.

A hidden desktop, the built ``exercise_hold``, and the real ``/usr/bin/chromium``
with the policy from ``app/lib/hold/search_tab.dart``. Types addresses into it
and reads the window title. Needs the network. Never the live display.

    (cd app && dart build cli -t bin/exercise_hold.dart -o build/hold)
    scripts/verify_search_tab.py
"""

from __future__ import annotations

from pathlib import Path
import subprocess
import sys
import tempfile
import time
from typing import Any

from leetcode_guard.tests._hold_desk import HOLD, URL, Desk

WIKI = "https://en.wikipedia.org/wiki/Binary_search"
LIST = "https://en.wikipedia.org/wiki/Linked_list"
OPEN = {
    "https://stackoverflow.com/questions/11227809": "Stack Overflow",
    WIKI: "Binary search - Wikipedia",
    "https://docs.python.org/3/library/bisect.html": "Python",
    "python bisect left": "DuckDuckGo",
}
"""What must open, and a word its title has then."""
SHUT = {
    "https://www.youtube.com/": "www.youtube.com",
    "https://leetcode.com/problems/two-sum/solutions/": "leetcode.com",
    "https://en.wikipedia.org.evil.com/": "en.wikipedia.org.evil.com",
    "chrome://extensions/": "chrome://extensions/",
    "chrome://settings/": "chrome://settings/",
    "chrome://flags/": "chrome://flags/",
    "file:///etc/passwd": "file:///etc/passwd",
    "view-source:https://duckduckgo.com/": "duckduckgo.com",
    "data:text/html,<title>hello</title>x": "data:text/html,",
}
"""What must not open, and the title of the "blocked" page: only the address."""
WAIT_S = 12.0


def titles(desk: Desk) -> list[str]:
    """The title of every window of the extra tab."""
    found: list[str] = []

    def walk(node: dict[str, Any]) -> None:
        if (node.get("window_properties") or {}).get("class") == "leetcode-search":
            found.append(node["name"])
        for child in node["nodes"] + node["floating_nodes"]:
            walk(child)

    walk(desk.i3("-t", "get_tree"))
    return found


def shows(desk: Desk, word: str, *, start: bool = False, wait: float = WAIT_S) -> bool:
    """Whether the one window gets ``word`` into its title (or before it) in time."""
    end = time.monotonic() + wait
    while time.monotonic() < end:
        now = titles(desk)
        if len(now) == 1 and (now[0].startswith(word) if start else word in now[0]):
            return True
        # Stack Overflow asks "are you human" after many runs. It did open: the
        # title of a blocked page is only its address.
        if word == "Stack Overflow" and now and now[0].startswith("Just a moment"):
            return True
        time.sleep(0.3)
    print("  shows instead:", titles(desk))
    return False


def go(desk: Desk, address: str, enter: str = "Return") -> None:
    """Type ``address`` into the address bar."""
    desk.keys("ctrl+l")
    subprocess.run(
        ["xdotool", "type", "--delay", "5", address], env=desk.env, check=True
    )
    desk.keys(enter)


def _link(desk: Desk) -> bool:
    """Ctrl+Enter on a link; again when the page was not there to search yet."""
    for _ in range(3):
        go(desk, WIKI)
        shows(desk, "Binary search - Wikipedia")
        time.sleep(1)
        desk.keys("ctrl+f")
        subprocess.run(["xdotool", "type", "linear search"], env=desk.env, check=True)
        time.sleep(1)
        desk.keys("Escape", "ctrl+Return")
        if shows(desk, "Linear search", wait=6):
            return True
    return False


def checks(desk: Desk) -> list[tuple[str, bool]]:
    """Every check in order, in the one browser."""
    hold = desk.start(str(HOLD), "--url", URL)
    seen = [("takes the screen", desk.wait_held())]
    desk.keys("ctrl+t")
    seen.append(("Ctrl+T opens the search page", shows(desk, "DuckDuckGo")))
    time.sleep(2)
    for address, word in OPEN.items():
        go(desk, address)
        seen.append((f"opens: {address}", shows(desk, word)))
    for address, word in SHUT.items():
        # From a page with a known title, so an old title is not a pass.
        go(desk, WIKI)
        known = shows(desk, "Binary search - Wikipedia")
        go(desk, address)
        blocked = shows(desk, word, start=True)
        time.sleep(1)  # a page that opens after all has its own title by now
        still = shows(desk, word, start=True)
        seen.append((f"shut: {address}", known and blocked and still))
    go(desk, LIST, "alt+Return")
    seen.append(("a new tab opens in the one tab", shows(desk, "Linked list")))
    seen.append(("so does a link", _link(desk)))
    if hold.stdin is not None:
        hold.stdin.close()
    hold.wait(5)
    time.sleep(2)
    seen.append(("the end of the hold closes it", titles(desk) == []))
    return seen


def main() -> int:
    """Run the checks on a hidden desktop."""
    with tempfile.TemporaryDirectory() as scratch:
        desk = Desk(Path(scratch))
        del desk.env["EXERCISE_SEARCH"]
        try:
            seen = checks(desk)
        finally:
            desk.close()
    for name, passed in seen:
        print("ok  " if passed else "FAIL", name)
    return 0 if all(passed for _, passed in seen) else 1


if __name__ == "__main__":
    sys.exit(main())
