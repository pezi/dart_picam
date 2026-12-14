// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'dial.dart';
import 'history.dart';

class DialOverlay extends CustomPainter {
  DialOverlay(this.points, this.dial, this.fraction);
  final List<Offset> points;
  final Dial? dial;
  final double? fraction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / view.width, size.height / view.height);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final d = dial;
    if (d != null) {
      final face = Rect.fromCircle(center: d.center, radius: d.radius);
      canvas.drawArc(
        face,
        d.start,
        d.sweep,
        false,
        pen
          ..color = Colors.black54
          ..strokeWidth = 6,
      );
      canvas.drawArc(
        face,
        d.start,
        d.sweep,
        false,
        pen
          ..color = Colors.white
          ..strokeWidth = 2,
      );
      if (fraction != null) {
        final sweep = fraction! * d.sweep;
        final tip = d.center + Offset.fromDirection(d.start + sweep, d.radius);
        canvas.drawArc(
          face,
          d.start,
          sweep,
          false,
          pen
            ..color = DemoColors.good
            ..strokeWidth = 4,
        );
        canvas.drawLine(
          d.center,
          tip,
          pen
            ..color = Colors.black54
            ..strokeWidth = 5,
        );
        canvas.drawLine(
          d.center,
          tip,
          pen
            ..color = DemoColors.good
            ..strokeWidth = 2,
        );
        canvas.drawCircle(tip, 6, pen..style = PaintingStyle.fill);
      }
    }
    for (final (i, p) in points.indexed) {
      final color = [
        Colors.white,
        const Color(0xff43c7ff),
        DemoColors.accent2,
      ][i];
      canvas.drawCircle(
        p,
        7,
        pen
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black87,
      );
      canvas.drawCircle(
        p,
        7,
        pen
          ..strokeWidth = 3
          ..color = color,
      );
      canvas.drawCircle(p, 1.5, pen..style = PaintingStyle.fill);
    }
  }

  @override
  bool shouldRepaint(DialOverlay old) =>
      old.dial != dial || old.fraction != fraction || old.points != points;
}

class Trend extends StatefulWidget {
  const Trend(this.log, {super.key});
  final GaugeLog log;
  @override
  State<Trend> createState() => _TrendState();
}

class _TrendState extends State<Trend> {
  Reading? selected;

  @override
  Widget build(BuildContext context) {
    final values = widget.log.readings;
    if (values.isEmpty) {
      return const DemoText(
        'Waiting for the first log entry',
        size: 20,
        color: DemoColors.dim,
      );
    }
    final d = widget.log.dial;
    final low = values.map((v) => v.value).reduce(min);
    final high = values.map((v) => v.value).reduce(max);
    final span = max(high - low, (d.maximum - d.minimum) * .02);
    final bottom = ((low + high - span) / 2)
        .clamp(d.minimum, max(d.minimum, d.maximum - span))
        .toDouble();
    final long = values.last.time.difference(values.first.time).inHours >= 24;
    String label(Reading r) => long
        ? r.time
              .toLocal()
              .toIso8601String()
              .substring(5, 16)
              .replaceFirst('T', ' ')
        : r.clock;
    final focus = values.contains(selected) ? selected : null;
    final first = values.map((r) => r.time.millisecondsSinceEpoch).reduce(min);
    final elapsed = max(
      1,
      values.map((r) => r.time.millisecondsSinceEpoch).reduce(max) - first,
    );
    double x(Reading r) => (r.time.millisecondsSinceEpoch - first) / elapsed;
    final points = [
      for (final r in values) Offset(x(r), 1 - (r.value - bottom) / span),
    ];
    final u = unitOf(context);
    return DemoPanel(
      padding: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DemoText(
                    focus == null ? '${values.length} logged' : label(focus),
                    size: 19,
                    bold: true,
                  ),
                ),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DemoText(
                    focus == null
                        ? 'Tap to inspect'
                        : '${d.format(focus.value)} ${d.unit}',
                    size: 19,
                    color: focus == null ? DemoColors.dim : DemoColors.good,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 120 * u,
            child: Row(
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final v in [bottom + span, bottom + span / 2, bottom])
                      DemoText(d.format(v), size: 17, color: DemoColors.dim),
                  ],
                ),
                SizedBox(width: 12 * u),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      void pick(Offset p, {bool toggle = false}) {
                        final t =
                            (p.dx - 4 * u) / (constraints.maxWidth - 8 * u);
                        final nearest = values.reduce(
                          (a, b) => (x(a) - t).abs() < (x(b) - t).abs() ? a : b,
                        );
                        setState(
                          () => selected = toggle && nearest == selected
                              ? null
                              : nearest,
                        );
                      }

                      return GestureDetector(
                        key: const ValueKey('chart'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (e) => pick(e.localPosition, toggle: true),
                        onHorizontalDragUpdate: (e) => pick(e.localPosition),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: 12 * u,
                            horizontal: 4 * u,
                          ),
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _Plot(
                              points,
                              focus == null ? -1 : values.indexOf(focus),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final r in [
                values.first,
                if (values.length > 1) values.last,
              ])
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DemoText(label(r), size: 17, color: DemoColors.dim),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Plot extends CustomPainter {
  _Plot(this.points, this.selected);
  final List<Offset> points;
  final int selected;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 1
      ..color = Colors.white12;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }
    final scaled = [for (final p in points) p.scale(size.width, size.height)];
    canvas.drawPath(
      Path()..addPolygon(scaled, false),
      pen
        ..color = DemoColors.good
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    final focus = selected < 0 ? scaled.last : scaled[selected];
    if (selected >= 0) {
      canvas.drawLine(
        Offset(focus.dx, 0),
        Offset(focus.dx, size.height),
        pen..color = DemoColors.accent2,
      );
    }
    canvas.drawCircle(focus, 4, pen..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_Plot old) =>
      selected != old.selected || old.points != points;
}

/// Numeric entry for touch-only devices without a system keyboard.
class NumberPad extends StatefulWidget {
  const NumberPad(this.title, this.initial, this.done, {super.key});
  final String title;
  final double initial;
  final ValueChanged<double?> done;
  @override
  State<NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<NumberPad> {
  String entry = '';
  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final number = double.tryParse(entry);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DemoText(widget.title, size: 22, color: DemoColors.dim),
        DemoText(
          entry.isEmpty ? '${widget.initial}' : entry,
          size: 40,
          color: entry.isEmpty ? DemoColors.dim : DemoColors.good,
        ),
        for (final row in ['789', '456', '123', '±0.'])
          Row(
            children: [
              for (final key in row.split(''))
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(4 * u),
                    child: DemoButton(
                      key: ValueKey('digit-$key'),
                      height: 74,
                      label: key,
                      onPressed: () => setState(() {
                        if (key == '±') {
                          entry = entry.startsWith('-')
                              ? entry.substring(1)
                              : '-$entry';
                        } else if (entry.length < 9 &&
                            (key != '.' || !entry.contains('.'))) {
                          entry += key;
                        }
                      }),
                    ),
                  ),
                ),
            ],
          ),
        Row(
          children: [
            Expanded(
              child: DemoButton(
                height: 64,
                label: 'Cancel',
                onPressed: () => widget.done(null),
              ),
            ),
            DemoButton(
              height: 64,
              icon: Icons.backspace_outlined,
              onPressed: entry.isEmpty
                  ? null
                  : () => setState(
                      () => entry = entry.substring(0, entry.length - 1),
                    ),
            ),
            Expanded(
              child: DemoButton(
                key: const ValueKey('done'),
                height: 64,
                label: 'Set',
                primary: true,
                onPressed: number == null ? null : () => widget.done(number),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
