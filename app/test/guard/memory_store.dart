import 'package:crdt_sync/crdt_sync.dart';

/// A sync backend in memory: path to text.
class MemoryStore implements RemoteStore, BulkMapReader {
  new([Map<String, String>? files]) : files = {...?files};

  final Map<String, String> files;

  /// What every call throws, when set.
  Exception? failure;

  void _check() {
    if (failure case final error?) throw error;
  }

  @override
  Future<List<String>> listDirectory(String path) async {
    _check();
    return {
      for (final key in files.keys)
        if (key.startsWith('$path/'))
          key.substring(path.length + 1).split('/').first,
    }.toList()..sort();
  }

  @override
  Future<String?> getFileText(String path) async {
    _check();
    return files[path];
  }

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    _check();
    files[path] = text;
  }

  @override
  Future<void> deleteFile(String path, {String message = ''}) async {
    files.remove(path);
  }

  @override
  void close() {}

  @override
  Future<bool> canAccessRemote() async => failure == null;

  @override
  Future<Map<String, String>> getStringMap(String path) async {
    _check();
    return {
      for (final MapEntry(:key, :value) in files.entries)
        if (key.startsWith('$path/')) key.substring(path.length + 1): value,
    };
  }
}
