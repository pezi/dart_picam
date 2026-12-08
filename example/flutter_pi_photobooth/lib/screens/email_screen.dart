// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';

import '../email_address.dart';
import '../email_keyboard.dart';
import '../photo_processor.dart';
import '../theme.dart';

/// Where the mail is.
enum MailState { typing, sending, sent, failed }

/// The address field with the keyboard, and what became of the mail.
class EmailScreen extends StatelessWidget {
  const EmailScreen({
    super.key,
    required this.photo,
    required this.address,
    required this.state,
    required this.onChanged,
    required this.onSend,
    required this.onBack,
    required this.onDone,
    required this.onRetry,
    this.error,
    this.endings = const [],
    this.qwertz = false,
  });

  final BoothPhoto photo;
  final String address;
  final MailState state;

  /// Why the mail failed.
  final String? error;
  final List<String> endings;
  final bool qwertz;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
  final VoidCallback onBack;
  final VoidCallback onDone;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final valid = isValidAddress(address);
    return Stack(
      fit: StackFit.expand,
      children: [
        // the photo, far in the background
        Image.memory(
          photo.jpeg,
          fit: BoxFit.cover,
          cacheWidth: 480,
          gaplessPlayback: true,
        ),
        const ColoredBox(color: Color(0xE00D0E13)),
        Padding(
          padding: EdgeInsets.fromLTRB(24 * u, 24 * u, 24 * u, 20 * u),
          child: Column(
            children: [
              SizedBox(
                height: 100 * u,
                child: Row(
                  children: [
                    _RoundButton(
                      key: const ValueKey('back'),
                      icon: Icons.arrow_back_rounded,
                      onTap: onBack,
                    ),
                    SizedBox(width: 18 * u),
                    Expanded(
                      child: _AddressField(address: address, valid: valid),
                    ),
                    SizedBox(width: 18 * u),
                    SizedBox(
                      width: 250 * u,
                      child: BoothButton(
                        key: const ValueKey('send-mail'),
                        label: 'Send',
                        icon: Icons.send_rounded,
                        primary: true,
                        height: 100,
                        onPressed: valid && state == MailState.typing
                            ? onSend
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 16 * u),
              Expanded(
                child: EmailKeyboard(
                  value: address,
                  onChanged: onChanged,
                  endings: endings,
                  qwertz: qwertz,
                ),
              ),
            ],
          ),
        ),
        if (state != MailState.typing)
          // nothing below reacts while the mail is on its way
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: ColoredBox(
              color: const Color(0xCC0D0E13),
              child: Center(child: _result(u)),
            ),
          ),
      ],
    );
  }

  Widget _result(double u) {
    final List<Widget> children;
    switch (state) {
      case MailState.sending:
        children = [
          SizedBox(
            width: 72 * u,
            height: 72 * u,
            child: CircularProgressIndicator(
              strokeWidth: 7 * u,
              color: BoothColors.accent,
            ),
          ),
          SizedBox(height: 28 * u),
          Text('Sending your photo…', style: TextStyle(fontSize: 36 * u)),
        ];
      case MailState.sent:
        children = [
          Icon(
            Icons.check_circle_rounded,
            size: 120 * u,
            color: BoothColors.good,
          ),
          SizedBox(height: 16 * u),
          Text(
            'Sent!',
            style: TextStyle(fontSize: 52 * u, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 8 * u),
          Text(
            'Your photo is on its way to\n$address',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26 * u, color: BoothColors.dim),
          ),
          SizedBox(height: 32 * u),
          BoothButton(
            key: const ValueKey('mail-done'),
            label: 'Done',
            icon: Icons.check_rounded,
            primary: true,
            onPressed: onDone,
          ),
        ];
      case MailState.failed:
      case MailState.typing:
        children = [
          Icon(
            Icons.error_outline_rounded,
            size: 110 * u,
            color: BoothColors.accent2,
          ),
          SizedBox(height: 16 * u),
          Text(
            'That did not work',
            style: TextStyle(fontSize: 44 * u, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 8 * u),
          Text(
            error ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26 * u, color: BoothColors.dim),
          ),
          SizedBox(height: 32 * u),
          BoothButton(
            key: const ValueKey('mail-retry'),
            label: 'Try again',
            icon: Icons.refresh_rounded,
            primary: true,
            onPressed: onRetry,
          ),
          SizedBox(height: 16 * u),
          BoothButton(
            key: const ValueKey('mail-back'),
            label: 'Change the address',
            icon: Icons.edit_rounded,
            onPressed: onBack,
          ),
        ];
    }
    return SizedBox(
      width: 620 * u,
      child: BoothPanel(
        padding: EdgeInsets.all(40 * u),
        color: const Color(0xF2181A22),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 100 * u,
        height: 100 * u,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: BoothColors.key,
          border: Border.all(color: Colors.white12),
        ),
        child: Icon(icon, size: 44 * u),
      ),
    );
  }
}

class _AddressField extends StatelessWidget {
  const _AddressField({required this.address, required this.valid});

  final String address;
  final bool valid;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Container(
      height: 100 * u,
      padding: EdgeInsets.symmetric(horizontal: 30 * u),
      decoration: BoxDecoration(
        color: const Color(0xFF14161D),
        borderRadius: BorderRadius.circular(50 * u),
        border: Border.all(
          color: valid ? BoothColors.good : Colors.white24,
          width: 2.5 * u,
        ),
      ),
      child: Row(
        children: [
          Icon(
            valid ? Icons.check_circle_rounded : Icons.alternate_email_rounded,
            size: 38 * u,
            color: valid ? BoothColors.good : BoothColors.dim,
          ),
          SizedBox(width: 18 * u),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Text(
                    address.isEmpty ? 'Your e-mail address' : address,
                    key: const ValueKey('address'),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 40 * u,
                      fontWeight: FontWeight.w500,
                      color: address.isEmpty
                          ? BoothColors.dim
                          : BoothColors.text,
                    ),
                  ),
                  if (address.isNotEmpty) _Cursor(height: 46 * u),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A blinking text cursor.
class _Cursor extends StatefulWidget {
  const _Cursor({required this.height});

  final double height;

  @override
  State<_Cursor> createState() => _CursorState();
}

class _CursorState extends State<_Cursor> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _blink,
      builder: (context, _) => Container(
        width: widget.height / 14,
        height: widget.height,
        margin: EdgeInsets.only(left: widget.height / 12),
        color: _blink.value < 0.5 ? BoothColors.accent : Colors.transparent,
      ),
    );
  }
}
