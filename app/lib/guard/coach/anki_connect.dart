/// Pushes cards into the running Anki desktop through its AnkiConnect add-on
/// (`leetcode_coach/anki_connect.py`).
///
/// Anki must be open with the add-on (2055492159): [AnkiConnect.available]
/// asks, everything else takes it for granted. A note is recognised by deck,
/// problem and front, so a second run edits it instead of adding it again.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/html_unescape.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Where the add-on listens.
final ankiAddress = Uri.http('127.0.0.1:8765');

/// Sends the JSON [body] of one request; gives the body of the answer.
/// Throws an [IOException] or a [TimeoutException] when there is none.
typedef AnkiSend = Future<String> Function(String body);

/// The real [AnkiSend], to [address].
AnkiSend ankiSender({
  Uri? address,
  Duration timeout = const Duration(seconds: 30),
}) => (body) async {
  final client = HttpClient();
  try {
    return await _post(client, address ?? ankiAddress, body).timeout(timeout);
  } finally {
    client.close(force: true);
  }
};

Future<String> _post(HttpClient client, Uri address, String body) async {
  final bytes = utf8.encode(body);
  final request = await client.postUrl(address);
  request
    ..persistentConnection = false
    // Without a length Dart sends chunks, which the add-on cannot read.
    ..contentLength = bytes.length
    ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
    ..add(bytes);
  final response = await request.close();
  final text = await utf8.decodeStream(response);
  if (response.statusCode ~/ 100 != 2) {
    throw HttpException('HTTP ${response.statusCode}', uri: address);
  }
  return text;
}

/// AnkiConnect answered with an error.
class AnkiConnectError implements Exception {
  /// The [action] asked for, and its [error].
  const new(this.action, this.error);

  /// What was asked for.
  final String action;

  /// What the add-on says went wrong.
  final Object error;

  @override
  String toString() => '$action: $error';
}

/// How many notes a push added, updated and deleted.
typedef NoteCounts = ({int added, int updated, int deleted});

/// The add-on's actions that the card builder needs.
class AnkiConnect {
  /// Asks through [_send].
  const new(this._send);

  final AnkiSend _send;

  Future<Object?> _call(String action, [Json params = const {}]) async {
    final answer = jsonDecode(
      await _send(
        plainJson({'action': action, 'version': 6, 'params': params}),
      ),
    );
    if (answer is! Json) {
      throw FormatException('AnkiConnect: no JSON object for $action');
    }
    return switch (answer['error']) {
      null || '' => answer['result'],
      final error => throw AnkiConnectError(action, error),
    };
  }

  Future<List<Object?>> _list(String action, Json params) async =>
      switch (await _call(action, params)) {
        final List<Object?> list => list,
        _ => throw FormatException('AnkiConnect: no list for $action'),
      };

  /// Whether Anki is open and the add-on answers.
  Future<bool> available() async {
    try {
      return await _call('version') != null;
    } on FormatException {
      // Something else listens there: that is not "Anki is closed".
      rethrow;
    } on Exception catch (error) {
      guardLog('AnkiConnect is not available: $error');
      return false;
    }
  }

  /// Creates the note type [name] unless the collection has it.
  Future<void> ensureModel({
    required String name,
    required List<String> fields,
    required String qfmt,
    required String afmt,
    required String css,
  }) async {
    if ((await _list('modelNames', const {})).contains(name)) return;
    await _call('createModel', {
      'modelName': name,
      'inOrderFields': fields,
      'css': css,
      'cardTemplates': [
        {'Name': 'Card 1', 'Front': qfmt, 'Back': afmt},
      ],
    });
  }

  /// Quotes the whole `field:value`: quotes after the colon match nothing.
  static String _term(String field, String value) =>
      '"$field:${value.replaceAll('"', r'\"')}"';

  /// The note of each unescaped front of this problem.
  ///
  /// Compared here and not by a search for the front: Anki's search treats
  /// `_ * \` specially and stores fields escaped, so it would miss notes.
  Future<Map<String, Object>> _byFront(String deck, String slug) async {
    final ids = await _list('findNotes', {
      'query': '${_term('deck', deck)} ${_term('Problem', slug)}',
    });
    if (ids.isEmpty) return {};
    final found = <String, Object>{};
    for (final note in await _list('notesInfo', {'notes': ids})) {
      if (note case {
        'noteId': final Object id,
        'fields': {'Front': {'value': final String front}},
      }) {
        found[htmlUnescape(front)] = id;
      } else {
        throw const FormatException('AnkiConnect: a note without a front');
      }
    }
    return found;
  }

  Future<void> _add(String deck, String model, String slug, Json fields) async {
    final id = await _call('addNote', {
      'note': {
        'deckName': deck,
        'modelName': model,
        'fields': {...fields, 'Problem': slug},
        'tags': ['leetcode', slug],
        'options': {'allowDuplicate': false, 'duplicateScope': 'deck'},
      },
    });
    // With Anki's "add to current deck" on, the note lands in the current
    // deck whatever deckName says.
    final cards = await _call('findCards', {'query': 'nid:$id'});
    await _call('changeDeck', {'cards': cards, 'deck': deck});
  }

  /// Adds or updates one note for each of [cards], whose texts are escaped.
  ///
  /// With [replace] the notes of this problem whose front is not in [cards]
  /// are deleted, so a new card set does not keep the cards it dropped.
  Future<NoteCounts> syncNotes(
    String deck,
    String model,
    String slug,
    List<Json> cards, {
    required bool replace,
  }) async {
    await _call('createDeck', {'deck': deck});
    final existing = await _byFront(deck, slug);
    final kept = <Object>{};
    var added = 0;
    var updated = 0;
    for (final card in cards) {
      final {'front': front as String, 'back': back as String} = card;
      final fields = {'Front': front, 'Back': back};
      if (existing[htmlUnescape(front)] case final id?) {
        await _call('updateNoteFields', {
          'note': {'id': id, 'fields': fields},
        });
        kept.add(id);
        updated++;
      } else {
        await _add(deck, model, slug, fields);
        added++;
      }
    }
    final stale = [
      if (replace)
        for (final id in existing.values)
          if (!kept.contains(id)) id,
    ];
    if (stale.isNotEmpty) await _call('deleteNotes', {'notes': stale});
    return (added: added, updated: updated, deleted: stale.length);
  }

  /// Has Anki sync with AnkiWeb, from where the phone gets the cards.
  Future<void> sync() => _call('sync');
}
