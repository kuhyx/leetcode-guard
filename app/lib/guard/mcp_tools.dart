/// What `tools/list` answers: the five tools as the Python server describes
/// them. A golden of the real server holds them equal.
library;

const _readsOnly = {
  'idempotentHint': true,
  'openWorldHint': false,
  'readOnlyHint': true,
};

/// The tools, in the order they are listed.
const List<Map<String, Object>> mcpTools = [
  {
    'annotations': _readsOnly,
    'description':
        'Everything the gate currently knows.\n'
        '\n'
        "Today's cost, the ledger position, the decision and its reason, "
        'integrity\n'
        'flags, the cached suggestion list, and ``unit``: the current '
        'unit, its\n'
        'phase (``theory``/``solve``/``none``), what the lock leads with '
        'and why.\n'
        '``null`` means "could not check", never zero.\n',
    'inputSchema': {'properties': <String, Object>{}, 'type': 'object'},
    'name': 'get_status',
    'outputSchema': {'type': 'object', 'additionalProperties': true},
    'title': 'LeetCode gate status',
  },
  {
    'annotations': _readsOnly,
    'description':
        'Just the credit position, for a status line or a quick check.\n'
        '\n'
        '``theory_credits`` (all time) and ``theory_credits_today`` are '
        "the ledger's\n"
        'trusted ``tutor-theory`` credits (``entry_id`` '
        '``theory:<day>:<n>``, 12\n'
        'taught minutes each, and +1 per finished module); '
        '``solve_credits`` is the\n'
        'rest of ``credits``.\n',
    'inputSchema': {'properties': <String, Object>{}, 'type': 'object'},
    'name': 'get_credits',
    'outputSchema': {'type': 'object', 'additionalProperties': true},
    'title': 'Solve credits and cost',
  },
  {
    'annotations': _readsOnly,
    'description':
        'Non-premium problems in the order the lock ranks them.\n'
        '\n'
        "In THEORY(u) and SOLVE(u) the current unit u's Easy problems "
        'lead\n'
        '(``_unit_rank.focus_key``); in ``none`` the curriculum order. '
        '``unit``\n'
        "names each row's block; ``theory`` says whether the tutor has "
        'taught it.\n'
        "The lock checks its top rows live; this list is the cache's "
        'order.\n'
        '\n'
        'Served from the cached pool. This never fetches, so it is '
        'always instant\n'
        'and never contributes to rate limiting.\n',
    'inputSchema': {
      'properties': {
        'limit': {'default': 14, 'type': 'integer'},
      },
      'type': 'object',
    },
    'name': 'get_suggested_problems',
    'outputSchema': {
      'properties': {
        'result': {
          'items': {'additionalProperties': true, 'type': 'object'},
          'type': 'array',
        },
      },
      'required': ['result'],
      'type': 'object',
    },
    'title': 'Suggested problems',
  },
  {
    'annotations': _readsOnly,
    'description':
        'Why the gate would lock or unlock right now, with the '
        'evidence.\n'
        '\n'
        'Also the current unit and phase, and '
        '``leads_with``/``lead_reason``: why the\n'
        'lock leads with theory or with problems.\n',
    'inputSchema': {'properties': <String, Object>{}, 'type': 'object'},
    'name': 'explain_lock',
    'outputSchema': {'type': 'object', 'additionalProperties': true},
    'title': 'Why the gate is locked',
  },
  {
    'annotations': _readsOnly,
    'description':
        'Solves that took over 20 min of active time though the theory '
        'was taught.\n'
        '\n'
        "Also the last 28 days' measured and unknown solves and the "
        'share under\n'
        '10 min (``null`` with no data). A solve the coach has reviewed '
        'is not\n'
        'flagged. Display-only: it reads ``attempts.json``, the ledger '
        'and the\n'
        'coach log, and writes nothing.\n',
    'inputSchema': {'properties': <String, Object>{}, 'type': 'object'},
    'name': 'get_flagged',
    'outputSchema': {'type': 'object', 'additionalProperties': true},
    'title': 'Slow solves to review',
  },
];
