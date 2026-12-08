// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// The rules for e-mail addresses typed on the on-screen keyboard.
///
/// The keyboard only offers lower-case ASCII letters, digits and
/// `@ . - _ +`. That covers nearly every address in use and keeps the keys
/// large; addresses with other characters cannot be entered.
library;

/// The key that deletes the last character.
const String backspaceKey = '\b';

/// Longest address accepted (RFC 5321).
const int maxAddressLength = 254;

final RegExp _address = RegExp(
  r'^[a-z0-9_+-]+(\.[a-z0-9_+-]+)*@[a-z0-9]([a-z0-9-]*[a-z0-9])?'
  r'(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$',
);

/// Whether [value] is a complete address a mail can be sent to.
bool isValidAddress(String value) =>
    value.length <= maxAddressLength &&
    value.indexOf('@') <= 64 &&
    _address.hasMatch(value);

/// Whether pressing [key] makes sense after [value].
///
/// [key] is a single character, [backspaceKey], or an ending of several
/// characters such as `@gmail.com` or `.com`.
bool canApplyKey(String value, String key) {
  if (key == backspaceKey) {
    return value.isNotEmpty;
  }
  if (key.isEmpty || value.length + key.length > maxAddressLength) {
    return false;
  }
  final at = value.indexOf('@');
  final last = value.isEmpty ? '' : value[value.length - 1];
  final first = key[0];
  if (first == '@') {
    // one @, after something that is not a dot
    return at < 0 && value.isNotEmpty && last != '.';
  }
  if (first == '.') {
    // no dot at the start of a part, no two dots in a row
    return value.isNotEmpty && last != '.' && last != '@';
  }
  if (at >= 0) {
    // the domain: letters, digits and hyphens inside a label
    if (first == '_' || first == '+') {
      return false;
    }
    if (first == '-') {
      return last != '@' && last != '.';
    }
  }
  return true;
}

/// [value] after pressing [key]; unchanged when the key is not allowed.
String applyKey(String value, String key) {
  if (!canApplyKey(value, key)) {
    return value;
  }
  if (key == backspaceKey) {
    return value.substring(0, value.length - 1);
  }
  return value + key;
}

/// The endings worth offering after [value]: mail providers before the `@`
/// is typed, top-level domains after it.
List<String> endingsFor(String value, List<String> endings) {
  final at = value.indexOf('@');
  if (at < 0) {
    return [
      for (final e in endings)
        if (e.startsWith('@') && canApplyKey(value, e)) e,
    ];
  }
  final domain = value.substring(at + 1);
  if (domain.isEmpty || domain.contains('.')) {
    return const [];
  }
  return [
    for (final e in endings)
      if (e.startsWith('.') && canApplyKey(value, e)) e,
  ];
}

/// Replaces every address in [text] by a placeholder, for log output.
String withoutAddresses(String text) =>
    text.replaceAll(RegExp(r'[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+'), '<address>');
