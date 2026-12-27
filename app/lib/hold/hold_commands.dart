/// The programs on the held screen: the page and the coach, or the tutor. The
/// extra tab is in `search_tab.dart`.
library;

/// `WM_CLASS` of the coach's window. `focus_sight.dart` knows the same name.
const kCoachClass = 'leetcode-coach';

/// `WM_CLASS` of the tutor's window (`--class=tutor` in its `run.sh`).
const kTutorClass = 'tutor';

/// The tutor's home page. Its launcher hands the lesson routes to the window
/// that is open, but opens a second one for this.
const kTutorHome = '/';

/// Both get their own scope, as in `browser.dart`: stopping the lock's service
/// must not close the page being solved in, and that service may not swap.
const kOwnScope = ['systemd-run', '--user', '--scope', '--collect', '--quiet'];

/// Opens [url] in a window of its own in kuhy's everyday, logged-in browser.
///
/// With the browser already running this hands the address over to it, and
/// the new window opens on the workspace in front (measured 2026-12-24).
List<String> pageCommand(String url, Map<String, String> env) => [
  ...kOwnScope,
  env['EXERCISE_BROWSER'] ?? 'helium-browser',
  '--new-window',
  url,
];

/// The tutor on [route], through its own launcher.
List<String> tutorCommand(String route, Map<String, String> env) => [
  ...kOwnScope,
  env['EXERCISE_TUTOR'] ?? '${env['HOME'] ?? ''}/.local/bin/tutor',
  '--route',
  route,
];

/// The clipboard keys of the coach's terminal, as an X resource.
///
/// On its own xterm pastes only text marked with the mouse (Shift+Insert, which
/// still works), so code copied on the page could not reach Claude. Ctrl+V
/// pastes with and without Shift: Claude's own Ctrl+V asks the display, which
/// the sandbox hides. Ctrl+Shift+C copies the marked text.
const kCoachKeys =
    '*VT100.translations: #override '
    r'Ctrl <Key>V: insert-selection(CLIPBOARD) \n '
    'Ctrl Shift <Key>C: copy-selection(CLIPBOARD)';

/// Runs Claude (`$1`, then its arguments) and, when its session is full,
/// starts the next one in the same terminal.
///
/// The coach does not go through the user's `claude` shell function, so this
/// does its part: the same flags, and `CC_CONTINUE_INPLACE`. At the context cap
/// `~/.claude/scripts/cc_continue_launch.py` writes the next session to that
/// file (the folder, then one argument per line) and ends this one. Without the
/// file it starts the next one unseen, and the screen stays stuck. A normal
/// exit writes no file, so the loop ends.
///
/// `--mcp-config` takes more than one value, so a flag must follow it.
const kCoachLoop = r'''
claude=$1; shift
dir=$HOME/.claude/cache/cc-continue/inplace
mkdir -p "$dir"
lean=$HOME/.claude/min-system-prompt.txt
mcp=$HOME/.claude/mcp-always/servers.json
while :; do
  if [ -f "$lean" ]; then
    set -- --strict-mcp-config --system-prompt-file "$lean" "$@"
    if [ -f "$mcp" ]; then set -- --mcp-config "$mcp" "$@"; fi
  fi
  req=$(mktemp -u "$dir/coach.XXXXXX")
  CC_CONTINUE_INPLACE=$req "$claude" "$@"
  mv "$req" "$req.taken" 2>/dev/null || break
  { IFS= read -r cwd; set --; while IFS= read -r a; do set -- "$@" "$a"; done; } <"$req.taken"
  rm -f "$req.taken"
  cd "$cwd" || cd "$HOME"
done
''';

/// Claude with `/leetcode <url>` in a terminal, in a sandbox.
///
/// The skill runs a script to fetch the problem, so Claude needs a shell, and
/// a shell could end the screen with one `i3-msg`. So the sandbox hides what
/// that takes: i3's and systemd's sockets (the runtime dir), the display's
/// key (`~/.Xauthority`) and every process outside it.
///
/// xterm, because it has no key that opens a second, free terminal.
List<String> coachCommand(String url, Map<String, String> env) {
  final home = env['HOME'] ?? '/';
  final runtime = env['XDG_RUNTIME_DIR'];
  return [
    ...kOwnScope,
    'xterm',
    ...['-class', kCoachClass, '-title', 'Claude', '-xrm', kCoachKeys],
    ...['-fa', 'DejaVu Sans Mono', '-fs', '11', '-bg', '#1a1a1a'],
    ...['-fg', '#e0e0e0', '-e'],
    ...['bwrap', '--dev-bind', '/', '/', '--unshare-pid', '--proc', '/proc'],
    '--die-with-parent',
    if (runtime != null) ...['--tmpfs', runtime],
    ...['--tmpfs', '/tmp/.X11-unix'],
    ...['--ro-bind', '/dev/null', env['XAUTHORITY'] ?? '$home/.Xauthority'],
    for (final name in const [
      'DISPLAY',
      'XAUTHORITY',
      'WAYLAND_DISPLAY',
      'I3SOCK',
      'DBUS_SESSION_BUS_ADDRESS',
    ]) ...['--unsetenv', name],
    ...['--chdir', env['EXERCISE_COACH_DIR'] ?? home],
    ...['sh', '-c', kCoachLoop, 'coach'],
    env['EXERCISE_CLAUDE'] ?? '$home/.local/bin/claude',
    '/leetcode $url',
  ];
}
