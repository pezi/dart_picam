import 'package:flutter_pi_photobooth/email_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<String Function()> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 500),
    bool qwertz = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var value = '';
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => EmailKeyboard(
            value: value,
            qwertz: qwertz,
            endings: const ['@gmail.com', '@gmx.at', '.com', '.at'],
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );
    return () => value;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
  }

  testWidgets('types an address', (tester) async {
    final value = await pump(tester);
    for (final k in ['key-a', 'key-n', 'key-.', 'key-1', 'key-@', 'key-b']) {
      await tap(tester, k);
    }
    expect(value(), 'an.1@b');
    await tap(tester, 'ending-.at');
    expect(value(), 'an.1@b.at');
    await tap(tester, 'key-backspace');
    expect(value(), 'an.1@b.a');
  });

  testWidgets('endings follow the position', (tester) async {
    final value = await pump(tester);
    expect(find.byKey(const ValueKey('ending-@gmail.com')), findsNothing);
    await tap(tester, 'key-a');
    expect(find.byKey(const ValueKey('ending-@gmail.com')), findsOneWidget);
    expect(find.byKey(const ValueKey('ending-.com')), findsNothing);
    await tap(tester, 'ending-@gmx.at');
    expect(value(), 'a@gmx.at');
    expect(find.byKey(const ValueKey('ending-@gmail.com')), findsNothing);
    expect(find.byKey(const ValueKey('ending-.com')), findsNothing);
  });

  testWidgets('keys that make no sense do nothing', (tester) async {
    final value = await pump(tester);
    await tap(tester, 'key-@');
    await tap(tester, 'key-.');
    await tap(tester, 'key-backspace');
    expect(value(), '');
    await tap(tester, 'key-a');
    await tap(tester, 'key-@');
    await tap(tester, 'key-@');
    await tap(tester, 'key-_');
    expect(value(), 'a@');
  });

  testWidgets('backspace repeats while held', (tester) async {
    final value = await pump(tester);
    for (final k in 'abcdefgh'.split('')) {
      await tap(tester, 'key-$k');
    }
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('key-backspace'))),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(value(), 'abcdefg');
    await tester.pump(const Duration(milliseconds: 300));
    expect(value(), 'abcdefg');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 70));
    }
    expect(value().length, inInclusiveRange(1, 4));
    await gesture.up();
    final after = value();
    await tester.pump(const Duration(milliseconds: 500));
    expect(value(), after);
  });

  testWidgets('layouts and key size on a small screen', (tester) async {
    await pump(tester, size: const Size(800, 300), qwertz: true);
    // qwertz: y is in the bottom row of letters, z in the top one
    final y = tester.getCenter(find.byKey(const ValueKey('key-y')));
    final z = tester.getCenter(find.byKey(const ValueKey('key-z')));
    expect(y.dy, greaterThan(z.dy));
    // every key is a comfortable target for a finger
    final size = tester.getSize(find.byKey(const ValueKey('key-q')));
    expect(size.width, greaterThan(60));
    expect(size.height, greaterThan(48));
  });
}
