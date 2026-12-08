import 'package:flutter_pi_photobooth/email_address.dart';
import 'package:flutter_test/flutter_test.dart';

String type(Iterable<String> keys) => keys.fold('', applyKey);

void main() {
  test('valid addresses', () {
    for (final address in [
      'a@b.at',
      'anna.muster@gmail.com',
      'first_last+tag@mail.example.org',
      'x-1@a-b.co',
      '123@456.com',
    ]) {
      expect(isValidAddress(address), isTrue, reason: address);
    }
  });

  test('invalid addresses', () {
    for (final address in [
      '',
      'anna',
      'anna@',
      '@gmail.com',
      'anna@gmail',
      'anna@gmail.c',
      'anna@gmail.',
      'anna@.com',
      '.anna@gmail.com',
      'anna.@gmail.com',
      'an..na@gmail.com',
      'anna@gm_ail.com',
      'anna@-gmail.com',
      'anna@gmail-.com',
      'anna@gmail.com.',
      'a@b@c.com',
      'Anna@gmail.com',
      'anna @gmail.com',
      '${'a' * 65}@gmail.com',
    ]) {
      expect(isValidAddress(address), isFalse, reason: address);
    }
  });

  test('typing an address', () {
    expect(type('anna@gmx.at'.split('')), 'anna@gmx.at');
    expect(type(['a', 'n', '@gmail.com']), 'an@gmail.com');
    expect(type(['a', '@', 'b', '.com']), 'a@b.com');
  });

  test('keys that make no sense are ignored', () {
    expect(type(['@']), '');
    expect(type(['.']), '');
    expect(type(['a', '.', '.']), 'a.');
    expect(type(['a', '.', '@']), 'a.');
    expect(type(['a', '@', '@']), 'a@');
    expect(type(['a', '@', '.']), 'a@');
    expect(type(['a', '@', '-']), 'a@');
    expect(type(['a', '@', 'b', '_', '+']), 'a@b');
    expect(type(['a', '@', 'b', '@gmail.com']), 'a@b');
    expect(type([backspaceKey]), '');
    expect(applyKey('a' * maxAddressLength, 'b'), 'a' * maxAddressLength);
  });

  test('backspace', () {
    expect(type(['a', 'b', backspaceKey]), 'a');
    expect(type(['a', '@gmail.com', backspaceKey]), 'a@gmail.co');
  });

  test('endings', () {
    const endings = ['@gmail.com', '@gmx.at', '.com', '.at'];
    expect(endingsFor('', endings), isEmpty);
    expect(endingsFor('anna', endings), ['@gmail.com', '@gmx.at']);
    expect(endingsFor('anna.', endings), isEmpty);
    expect(endingsFor('anna@', endings), isEmpty);
    expect(endingsFor('anna@gmx', endings), ['.com', '.at']);
    expect(endingsFor('anna@gmx.', endings), isEmpty);
    expect(endingsFor('anna@gmx.at', endings), isEmpty);
  });

  test('addresses are removed from log text', () {
    expect(
      withoutAddresses('550 <anna.m@gmail.com> rejected'),
      '550 <<address>> rejected',
    );
  });
}
