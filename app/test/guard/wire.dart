import 'dart:convert';
import 'dart:io';

/// The headers the golden rows keep.
const _kept = ['allow', 'access-control-'];

/// Sends the raw [request] to the loopback [port]: the status and the headers
/// that matter, or null when the server hung up without an answer.
Future<(int, Map<String, String>)?> ask(
  int port,
  String request, {
  bool close = false,
}) async {
  final link = await Socket.connect(InternetAddress.loopbackIPv4, port);
  link.add(utf8.encode(request));
  if (close) await link.close();
  final reply = await utf8.decoder
      .bind(link)
      .join()
      .timeout(const Duration(seconds: 10));
  link.destroy();
  if (reply.isEmpty) return null;
  final head = reply.split('\r\n\r\n').first.split('\r\n');
  final headers = <String, String>{};
  for (final line in head.skip(1)) {
    final at = line.indexOf(': ');
    final name = line.substring(0, at).toLowerCase();
    if (_kept.any(name.startsWith)) headers[name] = line.substring(at + 2);
  }
  return (int.parse(head.first.split(' ')[1]), headers);
}
