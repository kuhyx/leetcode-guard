/// Work derived from a file's bytes and the HMAC key's bytes, remembered
/// (`_content_memo.py`).
///
/// Keyed on digests of the bytes, so an edited file or a rotated key is a new
/// key; file times could miss a same-size rewrite.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Entries kept per memo: the live files and a generation or two before.
const memoEntries = 8;

/// The hex digest of [data].
String digest(List<int> data) => sha256.convert(data).toString();

/// The digest of the key in [keyPath], `unreadable` when it cannot be read.
/// Read on every call, so a swapped key is honoured at once.
String keyDigest([String keyPath = defaultKeyPath]) {
  try {
    return digest(File(keyPath).readAsBytesSync());
  } on FileSystemException {
    guardLog('cannot read the HMAC key $keyPath');
    return 'unreadable';
  }
}

/// The digest of the file [path], null when it cannot be read.
String? fileDigest(String path) {
  try {
    return digest(File(path).readAsBytesSync());
  } on FileSystemException {
    guardLog('cannot read $path; going without the memo');
    return null;
  }
}

/// A small bounded map from a content key to a result. Keys are compared by
/// value, so records work.
class ContentMemo<V extends Object> {
  final _items = <Object, V>{};

  /// The remembered result for [key], or null.
  V? get(Object key) => _items[key];

  /// Remembers [value]; the oldest entry goes past [memoEntries].
  void put(Object key, V value) {
    _items
      ..remove(key)
      ..[key] = value;
    while (_items.length > memoEntries) {
      _items.remove(_items.keys.first);
    }
  }

  /// Forgets everything.
  void clear() => _items.clear();
}
