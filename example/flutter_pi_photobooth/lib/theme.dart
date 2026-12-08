// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';

/// Colours of the photobooth.
abstract final class BoothColors {
  static const Color background = Color(0xFF0D0E13);
  static const Color panel = Color(0xB3181A22);
  static const Color key = Color(0xFF242733);
  static const Color keyPressed = Color(0xFF3A3F52);
  static const Color accent = Color(0xFFFF4F6D);
  static const Color accent2 = Color(0xFFFF8A5B);
  static const Color good = Color(0xFF3DDC97);
  static const Color text = Colors.white;
  static const Color dim = Color(0xFF9AA0B4);

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, accent2],
  );
}

/// One design unit in logical pixels: the layout is drawn for a screen
/// 720 units high and scaled to the real one, so that buttons keep their
/// share of the screen from 800x480 to 1920x1080.
double unitOf(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide / 720;

/// A dark translucent panel with rounded corners.
class BoothPanel extends StatelessWidget {
  const BoothPanel({
    super.key,
    required this.child,
    this.padding,
    this.radius = 28,
    this.color = BoothColors.panel,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius * u),
        border: Border.all(color: Colors.white12, width: 1),
      ),
      child: Padding(padding: padding ?? EdgeInsets.all(12 * u), child: child),
    );
  }
}

/// A large button for fingers: icon and label, filled with the accent
/// gradient when [primary].
class BoothButton extends StatefulWidget {
  const BoothButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.height = 92,
    this.expand = true,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final double height;
  final bool expand;

  @override
  State<BoothButton> createState() => _BoothButtonState();
}

class _BoothButtonState extends State<BoothButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final enabled = widget.onPressed != null;
    final radius = BorderRadius.circular(widget.height * u / 2);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: const Duration(milliseconds: 90),
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.35,
          duration: const Duration(milliseconds: 150),
          child: Container(
            height: widget.height * u,
            width: widget.expand ? double.infinity : null,
            padding: EdgeInsets.symmetric(horizontal: 32 * u),
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: widget.primary ? BoothColors.accentGradient : null,
              color: widget.primary
                  ? null
                  : (_down ? BoothColors.keyPressed : BoothColors.key),
              border: widget.primary
                  ? null
                  : Border.all(color: Colors.white12, width: 1),
              boxShadow: widget.primary && enabled
                  ? [
                      BoxShadow(
                        color: BoothColors.accent.withValues(alpha: 0.35),
                        blurRadius: 24 * u,
                        offset: Offset(0, 8 * u),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 36 * u, color: BoothColors.text),
                  SizedBox(width: 14 * u),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 30 * u,
                        fontWeight: FontWeight.w600,
                        color: BoothColors.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
