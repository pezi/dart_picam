// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// What a code holds, for the result card. The text of a code is taken
// apart by the parsers that come with zxing_lib. This file does not use
// Flutter.

import 'package:zxing_lib/client.dart';
import 'package:zxing_lib/zxing.dart';

import 'code_reader.dart';

/// What kind of thing a code holds.
enum CodeKind {
  wifi('Wi-Fi network'),
  web('Web address'),
  link('Link'),
  contact('Contact'),
  email('E-mail'),
  phone('Phone number'),
  sms('Text message'),
  place('Place'),
  calendar('Calendar entry'),
  product('Product number'),
  book('Book (ISBN)'),
  text('Text');

  const CodeKind(this.label);

  /// The name for the screen.
  final String label;
}

/// The content of a code as the result card shows it.
class CodeContent {
  const CodeContent(this.kind, this.title, [this.details = const []]);

  final CodeKind kind;

  /// The main line: the name of the network, the address, the number.
  final String title;

  /// More lines, each with what it is and its value.
  final List<(String, String)> details;

  /// The value of the detail [label], if there is one.
  String? detail(String label) =>
      details.where((d) => d.$1 == label).firstOrNull?.$2;

  // not the content: this may end up in a log
  @override
  String toString() => '${kind.label} with ${details.length} more lines';
}

/// Takes the [text] of a code of [format] apart.
CodeContent contentOf(String text, CodeFormat format) {
  final ParsedResult parsed;
  try {
    parsed = ResultParser.parseResult(Result(text, null, null, format.zxing));
  } catch (_) {
    // a text that looks like a contact or an event but is not a proper one
    return CodeContent(CodeKind.text, text);
  }
  List<(String, String)> lines(List<(String, String?)> all) => [
    for (final (label, value) in all)
      if (value != null && value.trim().isNotEmpty) (label, value.trim()),
  ];
  String? joined(List<String>? values) =>
      values == null || values.isEmpty ? null : values.join(', ');

  switch (parsed) {
    case WifiParsedResult():
      final open =
          parsed.networkEncryption.isEmpty ||
          parsed.networkEncryption.toLowerCase() == 'nopass';
      return CodeContent(
        CodeKind.wifi,
        parsed.ssid,
        lines([
          (
            'Security',
            open ? 'none, an open network' : parsed.networkEncryption,
          ),
          ('Password', open ? null : parsed.password),
          ('Hidden', parsed.hidden ? 'yes' : null),
        ]),
      );
    case URIParsedResult():
      final address = parsed.uri;
      final lower = address.toLowerCase();
      final web = lower.startsWith('http://') || lower.startsWith('https://');
      return CodeContent(
        web ? CodeKind.web : CodeKind.link,
        address,
        lines([
          ('Title', parsed.title),
          // worth a look before anybody opens it on another device
          ('Note', web && lower.startsWith('http://') ? 'not encrypted' : null),
        ]),
      );
    case AddressBookParsedResult():
      return CodeContent(
        CodeKind.contact,
        parsed.names?.firstOrNull ?? parsed.org ?? 'Contact',
        lines([
          ('Organisation', parsed.names == null ? null : parsed.org),
          ('Position', parsed.title),
          ('Phone', joined(parsed.phoneNumbers)),
          ('E-mail', joined(parsed.emails)),
          ('Address', joined(parsed.addresses)),
          ('Web', joined(parsed.urls)),
          ('Note', parsed.note),
        ]),
      );
    case EmailAddressParsedResult():
      return CodeContent(
        CodeKind.email,
        joined(parsed.tos) ?? 'E-mail',
        lines([('Subject', parsed.subject), ('Text', parsed.body)]),
      );
    case TelParsedResult():
      return CodeContent(CodeKind.phone, parsed.number ?? text);
    case SMSParsedResult():
      return CodeContent(
        CodeKind.sms,
        joined(parsed.numbers) ?? 'Text message',
        lines([('Subject', parsed.subject), ('Text', parsed.body)]),
      );
    case GeoParsedResult():
      return CodeContent(
        CodeKind.place,
        '${_degrees(parsed.latitude, 'N', 'S')}, '
        '${_degrees(parsed.longitude, 'E', 'W')}',
        lines([
          (
            'Height',
            parsed.altitude > 0 ? '${parsed.altitude.round()} m' : null,
          ),
          ('Search', parsed.query),
        ]),
      );
    case CalendarParsedResult():
      return CodeContent(
        CodeKind.calendar,
        parsed.summary ?? 'Event',
        lines([
          ('Start', _when(parsed.startTimestamp, parsed.isStartAllDay)),
          (
            'End',
            parsed.endTimestamp < 0
                ? null
                : _when(parsed.endTimestamp, parsed.isEndAllDay),
          ),
          ('Place', parsed.location),
          ('Organiser', parsed.organizer),
          ('Text', parsed.description),
        ]),
      );
    case ISBNParsedResult():
      return hasValidCheckDigit(parsed.isbn)
          ? CodeContent(CodeKind.book, parsed.isbn)
          : CodeContent(CodeKind.text, text);
    case ProductParsedResult():
      // The reader checks the last digit; a number from elsewhere may be
      // wrong, and is then only a text.
      if (!hasValidCheckDigit(parsed.normalizedProductID)) {
        return CodeContent(CodeKind.text, text);
      }
      return CodeContent(
        CodeKind.product,
        parsed.productID,
        lines([
          (
            'As UPC-A',
            parsed.normalizedProductID == parsed.productID
                ? null
                : parsed.normalizedProductID,
          ),
        ]),
      );
    default:
      return CodeContent(CodeKind.text, text);
  }
}

/// Whether the last digit of a product number of 8, 12 or 13 digits (EAN-8,
/// UPC-A, EAN-13) fits the others.
bool hasValidCheckDigit(String digits) {
  if (!RegExp(r'^(\d{8}|\d{12}|\d{13})$').hasMatch(digits)) {
    return false;
  }
  var sum = 0;
  // from the right: the check digit counts once, its neighbour three times
  for (var i = 0; i < digits.length; i++) {
    final digit = digits.codeUnitAt(digits.length - 1 - i) - 0x30;
    sum += i.isOdd ? 3 * digit : digit;
  }
  return sum % 10 == 0;
}

String _degrees(double value, String positive, String negative) =>
    '${value.abs().toStringAsFixed(5)}° ${value < 0 ? negative : positive}';

/// [milliseconds] since 1970 as a day, with the time unless [allDay].
String _when(int milliseconds, bool allDay) {
  final time = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  String two(int n) => n.toString().padLeft(2, '0');
  final day = '${time.year}-${two(time.month)}-${two(time.day)}';
  return allDay ? day : '$day ${two(time.hour)}:${two(time.minute)}';
}
