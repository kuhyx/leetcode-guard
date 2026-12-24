/// The sites the one extra tab opens, on the PC and on the phone.
///
/// Plain Dart: the PC's hold runs without Flutter, the phone app without
/// `dart:io`.
library;

/// What opens; a name covers its subdomains. kuhy said yes to this list on
/// 2026-12-24: web search, Stack Overflow, MDN, Wikipedia, language docs.
const kSearchSites = [
  'duckduckgo.com',
  'stackoverflow.com',
  'challenges.cloudflare.com', // Stack Overflow's "are you human" box
  'developer.mozilla.org',
  'wikipedia.org',
  // The official docs of the languages LeetCode takes.
  'cppreference.com',
  'dart.dev',
  'dev.mysql.com',
  'doc.rust-lang.org',
  'docs.oracle.com',
  'docs.python.org',
  'docs.racket-lang.org',
  'docs.ruby-lang.org',
  'docs.scala-lang.org',
  'docs.swift.org',
  'erlang.org',
  'go.dev',
  'hexdocs.pm',
  'kotlinlang.org',
  'learn.microsoft.com',
  'php.net',
  'postgresql.org',
  'typescriptlang.org',
];
