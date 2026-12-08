// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A mail as the [FakeSmtpServer] received it.
class ReceivedMail {
  ReceivedMail(this.from, this.recipients, this.data);

  /// The address of `MAIL FROM`.
  final String from;

  /// The addresses of `RCPT TO`.
  final List<String> recipients;

  /// Headers and body.
  final String data;

  /// The first attachment, decoded, or `null`.
  Uint8List? get attachment {
    final start = data.indexOf(
      RegExp(r'Content-Disposition:\s*attachment', caseSensitive: false),
    );
    if (start < 0) {
      return null;
    }
    final body = data.indexOf('\r\n\r\n', start);
    final end = data.indexOf('\r\n--', body);
    if (body < 0 || end < 0) {
      return null;
    }
    final text = data.substring(body, end).replaceAll(RegExp(r'\s'), '');
    return base64.decode(text);
  }
}

/// A minimal SMTP server for tests: accepts every mail, without encryption
/// and without login, and keeps it in memory. It delivers nothing.
class FakeSmtpServer {
  FakeSmtpServer._(this._socket) {
    _socket.listen(_serve);
  }

  /// Starts the server on the loopback interface; port 0 picks a free one.
  static Future<FakeSmtpServer> start({int port = 0}) async => FakeSmtpServer._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, port),
  );

  final ServerSocket _socket;
  final StreamController<ReceivedMail> _mails = StreamController.broadcast();

  /// The mails received so far.
  final List<ReceivedMail> received = [];

  /// Every mail as it arrives.
  Stream<ReceivedMail> get mails => _mails.stream;

  int get port => _socket.port;

  Future<void> close() async {
    await _socket.close();
    await _mails.close();
  }

  void _serve(Socket client) {
    var from = '';
    var recipients = <String>[];
    StringBuffer? data;
    var pending = '';
    void reply(String line) => client.write('$line\r\n');
    String address(String line) {
      final match = RegExp(r'<([^>]*)>').firstMatch(line);
      return match?.group(1) ?? '';
    }

    reply('220 localhost fake SMTP server, delivers nothing');
    client
        .cast<List<int>>()
        .transform(latin1.decoder)
        .listen(
          (chunk) {
            pending += chunk;
            for (;;) {
              final end = pending.indexOf('\r\n');
              if (end < 0) {
                break;
              }
              var line = pending.substring(0, end);
              pending = pending.substring(end + 2);
              if (data != null) {
                if (line == '.') {
                  final mail = ReceivedMail(from, recipients, data.toString());
                  received.add(mail);
                  _mails.add(mail);
                  data = null;
                  recipients = <String>[];
                  reply('250 OK');
                } else {
                  if (line.startsWith('..')) {
                    line = line.substring(1);
                  }
                  data!.write('$line\r\n');
                }
                continue;
              }
              final command = line.toUpperCase();
              if (command.startsWith('EHLO') || command.startsWith('HELO')) {
                client.write('250-localhost\r\n250 SIZE 52428800\r\n');
              } else if (command.startsWith('MAIL FROM')) {
                from = address(line);
                reply('250 OK');
              } else if (command.startsWith('RCPT TO')) {
                recipients.add(address(line));
                reply('250 OK');
              } else if (command == 'DATA') {
                data = StringBuffer();
                reply('354 End data with <CR><LF>.<CR><LF>');
              } else if (command == 'RSET' || command == 'NOOP') {
                reply('250 OK');
              } else if (command == 'QUIT') {
                reply('221 Bye');
                client.close();
              } else {
                reply('502 Command not implemented');
              }
            }
          },
          onError: (Object _) => client.destroy(),
          onDone: client.destroy,
        );
  }
}
