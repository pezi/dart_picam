// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';

/// Colours of the example apps.
abstract final class DemoColors {
  static const Color background = Color(0xFF0D0E13);
  static const Color panel = Color(0xCC181A22);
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

/// The dark theme of the example apps.
ThemeData demoTheme() => ThemeData(
  brightness: Brightness.dark,
  useMaterial3: true,
  scaffoldBackgroundColor: DemoColors.background,
  colorScheme: ColorScheme.fromSeed(
    seedColor: DemoColors.accent,
    brightness: Brightness.dark,
  ),
);

/// One design unit in logical pixels: the layouts are drawn for a screen
/// 720 units high and scaled to the real one, so that touch targets keep
/// their share of the screen from 800x480 to 1920x1080.
double unitOf(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide / 720;

/// Text in design units.
class DemoText extends StatelessWidget {
  const DemoText(
    this.text, {
    super.key,
    this.size = 24,
    this.bold = false,
    this.color = DemoColors.text,
    this.align,
    this.maxLines,
  });

  final String text;
  final double size;
  final bool bold;
  final Color color;
  final TextAlign? align;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size * unitOf(context),
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// A dark translucent panel with rounded corners.
class DemoPanel extends StatelessWidget {
  const DemoPanel({
    super.key,
    required this.child,
    this.padding = 14,
    this.radius = 24,
    this.color = DemoColors.panel,
  });

  final Widget child;
  final double padding;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius * u),
        border: Border.all(color: Colors.white12),
      ),
      child: Padding(padding: EdgeInsets.all(padding * u), child: child),
    );
  }
}

/// A large button for fingers: icon and label, filled with the accent
/// gradient when [primary]. Without [label] it is round.
class DemoButton extends StatefulWidget {
  const DemoButton({
    super.key,
    required this.onPressed,
    this.label,
    this.icon,
    this.primary = false,
    this.selected = false,
    this.height = 84,
    this.expand = false,
  });

  final String? label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;

  /// Shown white, for a choice that is switched on.
  final bool selected;
  final double height;
  final bool expand;

  @override
  State<DemoButton> createState() => _DemoButtonState();
}

class _DemoButtonState extends State<DemoButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final enabled = widget.onPressed != null;
    final height = widget.height * u;
    final foreground = widget.selected
        ? DemoColors.background
        : DemoColors.text;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _down ? 0.95 : 1,
        duration: const Duration(milliseconds: 90),
        child: Opacity(
          opacity: enabled ? 1 : 0.35,
          child: Container(
            height: height,
            width: widget.label == null
                ? height
                : (widget.expand ? double.infinity : null),
            padding: widget.label == null
                ? null
                : EdgeInsets.symmetric(horizontal: 0.36 * height),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2),
              gradient: widget.primary ? DemoColors.accentGradient : null,
              color: widget.primary
                  ? null
                  : widget.selected
                  ? Colors.white
                  : (_down ? DemoColors.keyPressed : DemoColors.key),
              border: widget.primary || widget.selected
                  ? null
                  : Border.all(color: Colors.white12),
            ),
            child: Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null)
                  Icon(widget.icon, size: 0.44 * height, color: foreground),
                if (widget.icon != null && widget.label != null)
                  SizedBox(width: 0.14 * height),
                if (widget.label != null)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.label!,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 0.34 * height,
                          fontWeight: FontWeight.w600,
                          color: foreground,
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

/// A row of buttons of which one is selected. The button of a value has
/// the key `ValueKey('<keyPrefix>-<value>')`.
class DemoChoice<T> extends StatelessWidget {
  const DemoChoice({
    super.key,
    required this.values,
    required this.selected,
    required this.onSelected,
    required this.keyPrefix,
    this.label,
    this.height = 64,
    this.enabled = true,
  });

  final List<T> values;
  final T selected;
  final ValueChanged<T> onSelected;
  final String keyPrefix;

  /// The text for a value, by default its `toString()`.
  final String Function(T value)? label;
  final double height;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Wrap(
      spacing: 10 * u,
      runSpacing: 10 * u,
      children: [
        for (final value in values)
          DemoButton(
            key: ValueKey(
              '$keyPrefix-${value is Enum ? value.name : value.toString()}',
            ),
            label: label?.call(value) ?? '$value',
            height: height,
            selected: value == selected,
            onPressed: enabled ? () => onSelected(value) : null,
          ),
      ],
    );
  }
}
