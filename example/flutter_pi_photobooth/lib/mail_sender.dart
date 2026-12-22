// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

/// The mail account of the photobooth, read from a JSON file:
///
/// ```json
/// {
///   "host": "smtp.example.com",
///   "port": 587,
///   "ssl": false,
///   "username": "booth@example.com",
///   "password": "...",
///   "from": "booth@example.com",
///   "fromName": "Photobooth",
///   "subject": "Your photo",
///   "text": "Here is your photo."
/// }
/// ```
///
/// With `"ssl": false` the connection starts unencrypted and is upgraded
/// with STARTTLS (port 587); `"ssl": true` is for port 465. Mails are never
/// sent without encryption unless `"allowInsecure": true` is set.
class MailConfig {
  const MailConfig({
    required this.host,
    required this.from,
    this.port = 587,
    this.ssl = false,
    this.allowInsecure = false,
    this.username,
    this.password,
    this.fromName = 'Photobooth',
    this.subject = 'Your photo from the photobooth',
    this.text = 'Hello,\n\nhere is your photo from the photobooth.\n',
    this.timeout = const Duration(seconds: 40),
  });

  factory MailConfig.fromJson(Map<String, dynamic> json) {
    String? text(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final host = text('host');
    final username = text('username');
    final from = text('from') ?? username;
    if (host == null || from == null || !from.contains('@')) {
      throw const FormatException(
        'the mail settings need "host" and "from" (an e-mail address)',
      );
    }
    final ssl = json['ssl'] == true;
    const defaults = MailConfig(host: '', from: '');
    return MailConfig(
      host: host,
      from: from,
      port: json['port'] is int ? json['port'] as int : (ssl ? 465 : 587),
      ssl: ssl,
      allowInsecure: json['allowInsecure'] == true,
      username: username,
      password: text('password'),
      fromName: text('fromName') ?? defaults.fromName,
      subject: text('subject') ?? defaults.subject,
      text: text('text') ?? defaults.text,
      timeout: json['timeoutSeconds'] is int
          ? Duration(seconds: json['timeoutSeconds'] as int)
          : defaults.timeout,
    );
  }

  /// Reads the settings from [path]. Returns `null` when there is no such
  /// file; throws a [FormatException] when it cannot be understood.
  static MailConfig? load(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      return null;
    }
    final Object? json;
    try {
      json = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      throw FormatException('$path is not valid JSON: ${e.message}');
    } on FileSystemException catch (e) {
      // no permission, or not UTF-8
      throw FormatException('$path cannot be read: ${e.message}');
    }
    if (json is! Map<String, dynamic>) {
      throw FormatException('$path does not contain a JSON object');
    }
    return MailConfig.fromJson(json);
  }

  /// `~/.config/photobooth/mail.json`
  static String get defaultPath =>
      '${Platform.environment['HOME'] ?? '.'}/.config/photobooth/mail.json';

  final String host;
  final int port;
  final bool ssl;
  final bool allowInsecure;
  final String? username;
  final String? password;
  final String from;
  final String fromName;
  final String subject;
  final String text;
  final Duration timeout;
}

/// Why a mail could not be sent, in words for the screen.
class MailFailure implements Exception {
  const MailFailure(this.message, this.cause);

  /// For the user of the photobooth.
  final String message;

  /// For the log.
  final Object cause;

  @override
  String toString() => '$message (${cause.runtimeType}: $cause)';
}

/// Sends the photo [file] to [recipient]. Throws a [MailFailure].
Future<void> sendPhoto({
  required MailConfig config,
  required String recipient,
  required File file,
}) async {
  final server = SmtpServer(
    config.host,
    port: config.port,
    ssl: config.ssl,
    allowInsecure: config.allowInsecure,
    username: config.username,
    password: config.password,
  );
  final message = Message()
    ..from = Address(config.from, config.fromName)
    ..recipients.add(recipient)
    ..subject = config.subject
    ..text = config.text
    ..attachments = [FileAttachment(file, contentType: 'image/jpeg')];
  try {
    // the time limit of the package covers single steps, this one the whole
    await send(
      message,
      server,
      timeout: config.timeout,
    ).timeout(config.timeout);
  } on SmtpClientAuthenticationException catch (e) {
    throw MailFailure('The mail account of the photobooth was rejected.', e);
  } on SmtpUnsecureException catch (e) {
    throw MailFailure('The mail server offers no secure connection.', e);
  } on SmtpMessageValidationException catch (e) {
    throw MailFailure('This address was not accepted.', e);
  } on MailerException catch (e) {
    throw MailFailure('The mail server did not accept the photo.', e);
  } on TimeoutException catch (e) {
    // the package cannot stop a mail it is sending: it may still get through
    throw MailFailure(
      'The mail server did not answer in time. '
      'The photo may still arrive in a few minutes.',
      e,
    );
  } on IOException catch (e) {
    // SocketException, HandshakeException, ...
    throw MailFailure('No connection to the mail server.', e);
  } catch (e) {
    // an answer that is no text, a password that cannot be encoded, ...
    throw MailFailure('The photo could not be sent.', e);
  }
}
