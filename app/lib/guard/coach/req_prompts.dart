/// What the checker is run with and told (`leetcode_coach/req_check.py`).
library;

/// How long haiku gets.
const haikuTimeout = Duration(seconds: 50);

/// The free chain's share of a check, both rungs together: with haiku's time it
/// fits the relay's cap.
const localTimeout = Duration(seconds: 200);

/// `claude -p` without tools, MCP, hooks or a session file.
const haikuArgs = [
  '--model',
  'haiku',
  '--tools',
  '',
  '--strict-mcp-config',
  '--no-session-persistence',
  '--disable-slash-commands',
  '--settings',
  '{"disableAllHooks": true}',
];

/// The requirement checker's system prompt.
const checkSystem =
    "You check a student's requirement list for a programming problem. You are "
    'given the problem, the list, and a vocabulary of properties an operation '
    'can have. Decide which vocabulary properties the operation that solves '
    'the problem must have, and whether the list states each of them in any '
    'words. Reply with ONE JSON object and nothing else: '
    '{"verdict": "pass" | "incomplete", "missing": '
    '[<vocabulary property names>]}. '
    'Never name an operation, a data structure or an algorithm; only the '
    'property names from the vocabulary may appear in missing.';

/// The system prompt that tells code from prose.
const codeSystem =
    'You decide whether a chat message is program source code (a line or '
    'block someone would paste into a solution) or prose (a question or an '
    'idea, even one that mentions a symbol). Reply with ONE JSON object: '
    '{"code": '
    'true} or {"code": false}.';

/// The shape of a requirement verdict.
const Map<String, Object?> checkSchema = {
  'type': 'object',
  'properties': {
    'verdict': {
      'enum': ['pass', 'incomplete'],
    },
    'missing': {
      'type': 'array',
      'items': {'type': 'string'},
    },
  },
  'required': ['verdict', 'missing'],
};

/// The shape of a code-or-prose answer.
const Map<String, Object?> codeSchema = {
  'type': 'object',
  'properties': {
    'code': {'type': 'boolean'},
  },
  'required': ['code'],
};
