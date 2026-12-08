// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A mail server for trying the photobooth without a mail account:
//
//   dart run tool/fake_smtp.dart [port] [directory for the attachments]
//
// It accepts every mail on localhost, delivers nothing, and prints what it
// received. Matching settings for the photobooth:
//
//   {"host": "127.0.0.1", "port": 2525, "allowInsecure": true,
//    "from": "booth@example.com"}

import 'dart:io';

import 'package:flutter_pi_photobooth/fake_smtp.dart';

Future<void> main(List<String> arguments) async {
  final port = arguments.isEmpty ? 2525 : int.parse(arguments[0]);
  final directory = arguments.length > 1 ? arguments[1] : null;
  final server = await FakeSmtpServer.start(port: port);
  stdout.writeln('fake SMTP server on 127.0.0.1:${server.port}');
  var count = 0;
  await for (final mail in server.mails) {
    count++;
    final attachment = mail.attachment;
    stdout.writeln(
      'mail $count: from ${mail.from} to ${mail.recipients.join(', ')}, '
      'attachment of ${attachment?.length ?? 0} bytes',
    );
    if (directory != null && attachment != null) {
      final file = File('$directory/mail_$count.jpg');
      file.writeAsBytesSync(attachment);
      stdout.writeln('  saved as ${file.path}');
    }
  }
}
