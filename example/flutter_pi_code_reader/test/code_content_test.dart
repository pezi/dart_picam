// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:flutter_pi_code_reader/code_content.dart';
import 'package:flutter_pi_code_reader/code_reader.dart';
import 'package:flutter_pi_code_reader/test_codes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Wi-Fi network, with escaped characters', () {
    final content = contentOf(TestCodes.wifi.$1, CodeFormat.qr);
    expect(content.kind, CodeKind.wifi);
    expect(content.title, 'Demo Net');
    expect(content.detail('Security'), 'WPA');
    expect(content.detail('Password'), 'pass;word 42');
    expect(content.detail('Hidden'), isNull);
  });

  test('open and hidden Wi-Fi network', () {
    final open = contentOf('WIFI:T:nopass;S:Cafe;;', CodeFormat.qr);
    expect(open.kind, CodeKind.wifi);
    expect(open.title, 'Cafe');
    expect(open.detail('Security'), 'none, an open network');
    expect(open.detail('Password'), isNull);
    final hidden = contentOf('WIFI:T:WPA;S:Lab;P:x;H:true;;', CodeFormat.qr);
    expect(hidden.detail('Hidden'), 'yes');
  });

  test('web address and other links', () {
    final web = contentOf(TestCodes.web.$1, CodeFormat.qr);
    expect(web.kind, CodeKind.web);
    expect(web.title, 'https://pub.dev/packages/dart_picam');
    expect(web.detail('Note'), isNull);
    final plain = contentOf('http://example.org/a', CodeFormat.qr);
    expect(plain.kind, CodeKind.web);
    expect(plain.detail('Note'), 'not encrypted');
    final other = contentOf('otpauth://totp/demo?secret=ABC', CodeFormat.qr);
    expect(other.kind, CodeKind.link);
  });

  test('contact', () {
    final content = contentOf(TestCodes.contact.$1, CodeFormat.qr);
    expect(content.kind, CodeKind.contact);
    expect(content.title, 'Ada Lovelace');
    expect(content.detail('Organisation'), 'Analytical Engines');
    expect(content.detail('Phone'), '+44 20 7946 0018');
    expect(content.detail('E-mail'), 'ada@example.org');
    final mecard = contentOf(
      'MECARD:N:Hopper,Grace;TEL:+1555010;EMAIL:grace@example.org;;',
      CodeFormat.qr,
    );
    expect(mecard.kind, CodeKind.contact);
    expect(mecard.detail('Phone'), '+1555010');
  });

  test('e-mail, phone, text message', () {
    final mail = contentOf(
      'mailto:ada@example.org?subject=Hello&body=A%20text',
      CodeFormat.qr,
    );
    expect(mail.kind, CodeKind.email);
    expect(mail.title, 'ada@example.org');
    expect(mail.detail('Subject'), 'Hello');
    expect(mail.detail('Text'), 'A text');
    final phone = contentOf('tel:+431234567', CodeFormat.qr);
    expect(phone.kind, CodeKind.phone);
    expect(phone.title, '+431234567');
    final sms = contentOf('smsto:+431234567:See you at five', CodeFormat.qr);
    expect(sms.kind, CodeKind.sms);
    expect(sms.title, '+431234567');
    expect(sms.detail('Text'), 'See you at five');
  });

  test('place', () {
    final content = contentOf('geo:48.20849,16.37208,171', CodeFormat.qr);
    expect(content.kind, CodeKind.place);
    expect(content.title, '48.20849° N, 16.37208° E');
    expect(content.detail('Height'), '171 m');
    final south = contentOf('geo:-33.8568,-70.5', CodeFormat.qr);
    expect(south.title, '33.85680° S, 70.50000° W');
    expect(south.detail('Height'), isNull);
  });

  test('calendar entry', () {
    final content = contentOf(
      'BEGIN:VEVENT\nSUMMARY:Camera workshop\nDTSTART:20270312T180000\n'
      'DTEND:20270312T200000\nLOCATION:Room 3\nEND:VEVENT',
      CodeFormat.qr,
    );
    expect(content.kind, CodeKind.calendar);
    expect(content.title, 'Camera workshop');
    expect(content.detail('Start'), '2027-03-12 18:00');
    expect(content.detail('End'), '2027-03-12 20:00');
    expect(content.detail('Place'), 'Room 3');
  });

  test('product numbers', () {
    final ean = contentOf(TestCodes.ean13.$1, CodeFormat.ean13);
    expect(ean.kind, CodeKind.product);
    expect(ean.title, '4012345678901');
    expect(ean.details, isEmpty);
    expect(
      contentOf(TestCodes.ean8.$1, CodeFormat.ean8).kind,
      CodeKind.product,
    );
    expect(
      contentOf(TestCodes.upcA.$1, CodeFormat.upcA).kind,
      CodeKind.product,
    );
    final upcE = contentOf(TestCodes.upcE.$1, CodeFormat.upcE);
    expect(upcE.kind, CodeKind.product);
    expect(upcE.detail('As UPC-A'), '012345000065');
    final book = contentOf(TestCodes.isbn.$1, CodeFormat.ean13);
    expect(book.kind, CodeKind.book);
    expect(book.title, '9780306406157');
  });

  test('a product number with a wrong last digit is only a text', () {
    final content = contentOf('4012345678902', CodeFormat.ean13);
    expect(content.kind, CodeKind.text);
    expect(content.title, '4012345678902');
    expect(contentOf('9780306406158', CodeFormat.ean13).kind, CodeKind.text);
  });

  test('the same digits in another format are a text', () {
    final content = contentOf('4012345678901', CodeFormat.code128);
    expect(content.kind, CodeKind.text);
  });

  test('check digits', () {
    expect(hasValidCheckDigit('4012345678901'), isTrue);
    expect(hasValidCheckDigit('40123455'), isTrue);
    expect(hasValidCheckDigit('036000291452'), isTrue);
    expect(hasValidCheckDigit('012345000065'), isTrue);
    expect(hasValidCheckDigit('4012345678900'), isFalse);
    expect(hasValidCheckDigit('401234567890'), isFalse);
    expect(hasValidCheckDigit('40123455x'), isFalse);
    expect(hasValidCheckDigit(''), isFalse);
  });

  test('plain and broken texts', () {
    expect(contentOf('Hello', CodeFormat.qr).kind, CodeKind.text);
    expect(contentOf('', CodeFormat.qr).title, '');
    // looks like a contact, is none
    final broken = contentOf('BEGIN:VCARD', CodeFormat.qr);
    expect(broken.title, isNotEmpty);
    final event = contentOf(
      'BEGIN:VEVENT\nDTSTART:soon\nEND:VEVENT',
      CodeFormat.qr,
    );
    expect(event.kind, anyOf(CodeKind.text, CodeKind.calendar));
  });

  test('a content does not print what the code holds', () {
    final content = contentOf(TestCodes.wifi.$1, CodeFormat.qr);
    expect(content.toString(), isNot(contains('Demo Net')));
    expect(content.toString(), isNot(contains('pass')));
    const code = ScannedCode('secret', CodeFormat.qr, []);
    expect(code.toString(), isNot(contains('secret')));
  });
}
