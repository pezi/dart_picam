// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'email_address.dart';
import 'theme.dart';

/// An on-screen keyboard for e-mail addresses.
///
/// It has only what an address needs: lower-case letters, digits,
/// `@ . - _ +`, backspace, and endings such as `@gmail.com` that are typed
/// with one tap. Keys that make no sense at the current position are
/// dimmed. A key acts when the finger goes down, and backspace repeats
/// while it is held.
///
/// The keyboard fills the space it is given. Every key has the key
/// `ValueKey('key-<character>')`, backspace `ValueKey('key-backspace')` and
/// the endings `ValueKey('ending-<text>')`.
class EmailKeyboard extends StatelessWidget {
  const EmailKeyboard({
    super.key,
    required this.value,
    required this.onChanged,
    this.endings = const ['@gmail.com', '.com'],
    this.qwertz = false,
  });

  /// The address typed so far.
  final String value;

  /// Called with the address after every key.
  final ValueChanged<String> onChanged;

  /// The one-tap endings: providers (starting with `@`) and top-level
  /// domains (starting with `.`).
  final List<String> endings;

  /// Exchanges z and y, as on German keyboards.
  final bool qwertz;

  List<List<String>> get _rows => [
    '1234567890'.split(''),
    (qwertz ? 'qwertzuiop' : 'qwertyuiop').split(''),
    [...'asdfghjkl'.split(''), '_'],
    [...(qwertz ? 'yxcvbnm' : 'zxcvbnm').split(''), '-', '.', backspaceKey],
  ];

  void _press(String key) {
    final next = applyKey(value, key);
    if (next != value) {
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final gap = 8 * u;
    final offered = endingsFor(value, endings);
    Widget key(String k, {int flex = 1, String? label, bool accent = false}) =>
        Expanded(
          flex: flex,
          child: Padding(
            padding: EdgeInsets.all(gap / 2),
            child: _Key(
              key: ValueKey(
                k == backspaceKey
                    ? 'key-backspace'
                    : (k.length > 1 ? 'ending-$k' : 'key-$k'),
              ),
              label: label ?? k,
              icon: k == backspaceKey ? Icons.backspace_outlined : null,
              enabled: canApplyKey(value, k),
              repeat: k == backspaceKey,
              accent: accent,
              small: k.length > 1,
              onPressed: () => _press(k),
            ),
          ),
        );

    return Column(
      children: [
        for (final row in _rows)
          Expanded(child: Row(children: [for (final k in row) key(k)])),
        Expanded(
          child: Row(
            children: [
              key('@', flex: 4, accent: true),
              key('+', flex: 2),
              // the endings share the rest of the row; an empty slot keeps
              // the @ key where it is
              if (offered.isEmpty)
                const Spacer(flex: 14)
              else ...[
                for (final e in offered.take(4)) key(e, flex: 14 ~/ 4),
                if (offered.length < 4)
                  Spacer(flex: (14 ~/ 4) * (4 - offered.length)),
                const Spacer(flex: 14 % 4),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({
    super.key,
    required this.label,
    required this.onPressed,
    required this.enabled,
    this.icon,
    this.repeat = false,
    this.accent = false,
    this.small = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool enabled;
  final bool repeat;
  final bool accent;
  final bool small;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _down = false;
  Timer? _timer;

  void _press(PointerDownEvent event) {
    if (!widget.enabled) {
      return;
    }
    setState(() => _down = true);
    widget.onPressed();
    if (widget.repeat) {
      _timer = Timer(const Duration(milliseconds: 450), () {
        _timer = Timer.periodic(const Duration(milliseconds: 70), (_) {
          if (widget.enabled) {
            widget.onPressed();
          }
        });
      });
    }
  }

  void _release([PointerEvent? event]) {
    _timer?.cancel();
    _timer = null;
    if (_down && mounted) {
      setState(() => _down = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final color = widget.accent
        ? (_down ? BoothColors.accent2 : BoothColors.accent)
        : (_down ? BoothColors.keyPressed : BoothColors.key);
    // a Listener and not a tap recogniser: the key acts at once, and
    // several fingers can type at the same time
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _press,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.enabled ? color : color.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14 * u),
          border: Border.all(color: Colors.white10, width: 1),
        ),
        child: widget.icon != null
            ? Icon(
                widget.icon,
                size: 34 * u,
                color: widget.enabled ? BoothColors.text : Colors.white24,
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6 * u),
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: (widget.small ? 26 : 36) * u,
                      fontWeight: FontWeight.w500,
                      color: widget.enabled ? BoothColors.text : Colors.white24,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
