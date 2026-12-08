import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_pi_photobooth/fake_smtp.dart';
import 'package:flutter_pi_photobooth/mail_sender.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late File photo;
  // not a real picture, but with every byte value and long enough to be
  // split over many lines, some of them starting with a dot
  final bytes = Uint8List.fromList([
    for (var i = 0; i < 40000; i++) (i * 7 + i ~/ 256) & 0xff,
  ]);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('photobooth_test');
    photo = File('${directory.path}/photo.jpg')..writeAsBytesSync(bytes);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('a mail with the photo arrives at the server', () async {
    final server = await FakeSmtpServer.start();
    addTearDown(server.close);
    final config = MailConfig(
      host: '127.0.0.1',
      port: server.port,
      allowInsecure: true,
      from: 'booth@example.com',
      subject: 'Test photo',
    );

    await sendPhoto(
      config: config,
      recipient: 'guest@example.org',
      file: photo,
    );

    expect(server.received, hasLength(1));
    final mail = server.received.single;
    expect(mail.from, 'booth@example.com');
    expect(mail.recipients, ['guest@example.org']);
    expect(
      mail.data,
      contains(
        RegExp(
          r'^subject: Test photo\r$',
          multiLine: true,
          caseSensitive: false,
        ),
      ),
    );
    expect(mail.data, contains('image/jpeg'));
    expect(mail.attachment, bytes);
  });

  test('an unencrypted server is refused by default', () async {
    final server = await FakeSmtpServer.start();
    addTearDown(server.close);
    final config = MailConfig(
      host: '127.0.0.1',
      port: server.port,
      from: 'booth@example.com',
    );

    await expectLater(
      sendPhoto(config: config, recipient: 'guest@example.org', file: photo),
      throwsA(isA<MailFailure>()),
    );
    expect(server.received, isEmpty);
  });

  test('no server: a failure with a message for the screen', () async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final config = MailConfig(
      host: '127.0.0.1',
      port: port,
      allowInsecure: true,
      from: 'booth@example.com',
      timeout: const Duration(seconds: 5),
    );

    await expectLater(
      sendPhoto(config: config, recipient: 'guest@example.org', file: photo),
      throwsA(
        isA<MailFailure>().having(
          (f) => f.message,
          'message',
          'No connection to the mail server.',
        ),
      ),
    );
  });

  test('settings file', () {
    final file = File('${directory.path}/mail.json');
    expect(MailConfig.load(file.path), isNull);

    file.writeAsStringSync(
      '{"host": "smtp.example.com", "username": "a@example.com", '
      '"password": "secret", "ssl": true}',
    );
    final config = MailConfig.load(file.path)!;
    expect(config.host, 'smtp.example.com');
    expect(config.port, 465);
    expect(config.from, 'a@example.com');
    expect(config.allowInsecure, isFalse);

    file.writeAsStringSync('{"host": "smtp.example.com"}');
    expect(() => MailConfig.load(file.path), throwsFormatException);
    file.writeAsStringSync('not json');
    expect(() => MailConfig.load(file.path), throwsFormatException);
  });
}
