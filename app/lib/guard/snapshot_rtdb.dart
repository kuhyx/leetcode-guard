/// The snapshot's RTDB write with the reply switched off
/// (`_snapshot_rtdb.py`).
///
/// crdt_sync's own write makes RTDB send the whole body back, which would eat
/// the download quota every kuhy app shares.
///
/// `_snapshot_auth.py` has no twin here: it only re-exports `connect` of
/// `_firebase_session.py`, for the Python coach relay.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Gives a currently valid ID token.
typedef IdToken = Future<String> Function();

/// Writes text leaves to RTDB and asks for an empty reply; everything else
/// goes to [reader], so this is a whole store that can be encrypted around.
class SilentStore implements RemoteStore {
  /// A store writing to [databaseUrl].
  const new(
    this.databaseUrl,
    this.idToken, {
    required this.timeout,
    required this.reader,
  });

  /// The database's HTTPS origin.
  final String databaseUrl;

  /// The signed-in client's token.
  final IdToken idToken;

  /// How long one write may take.
  final Duration timeout;

  /// The signed-in client.
  final RemoteStore reader;

  /// Stores [text] at [path] as a JSON string. RTDB keeps no [message].
  ///
  /// Throws a [FirebaseSyncError] unless the database says it was stored.
  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    var end = databaseUrl.length;
    while (end > 0 && databaseUrl[end - 1] == '/') {
      end--;
    }
    final url = '${databaseUrl.substring(0, end)}/$path.json';
    final token = await idToken();
    final http = HttpClient();
    final int status;
    final String reply;
    try {
      (status, reply) = await _put(
        http,
        Uri.parse(url)
            .replace(queryParameters: {'auth': token, 'print': 'silent'}),
        plainJson(text),
      ).timeout(timeout);
    } on Exception catch (error) {
      // The type only: the message holds the URL, token and all.
      throw FirebaseSyncError(
        'network error writing $path: ${error.runtimeType}',
      );
    } finally {
      http.close(force: true);
    }
    // A redirect is not followed for a write, so it stored nothing.
    if (status >= HttpStatus.multipleChoices) {
      throw FirebaseSyncError(
        'writing $path failed: HTTP $status ${reply.trim()}',
      );
    }
  }

  Future<(int, String)> _put(HttpClient http, Uri url, String body) async {
    final request = await http.putUrl(url);
    request
      ..followRedirects = false
      ..headers.contentType = ContentType('application', 'json')
      ..contentLength = body.length
      ..add(ascii.encode(body));
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  }

  @override
  Future<List<String>> listDirectory(String path) => reader.listDirectory(path);

  @override
  Future<String?> getFileText(String path) => reader.getFileText(path);

  @override
  Future<void> deleteFile(String path, {String message = ''}) =>
      reader.deleteFile(path, message: message);

  @override
  Future<bool> canAccessRemote() => reader.canAccessRemote();

  @override
  void close() => reader.close();
}

/// A [SilentStore] with the token of the signed-in [client].
SilentStore silentStoreFor(
  FirebaseRestClient client, {
  required String databaseUrl,
  required Duration timeout,
}) => SilentStore(
  databaseUrl,
  client.auth.idToken,
  timeout: timeout,
  reader: client,
);
