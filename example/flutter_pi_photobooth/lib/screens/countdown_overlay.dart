// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../filters.dart';
import '../theme.dart';

/// What happens while photos are taken.
class Shooting {
  const Shooting({
    this.count,
    this.smile = false,
    this.developing = false,
    this.shot = 1,
    this.shots = 1,
    this.flash = 0,
    this.taken = const [],
  });

  /// The number of the countdown to show, if any.
  final int? count;

  /// The camera is taking the photo right now.
  final bool smile;

  /// The photos are taken and being put together.
  final bool developing;

  /// The photo being taken, from 1, of [shots].
  final int shot;
  final int shots;

  /// Changes with every photo taken, to trigger the flash.
  final int flash;

  /// The JPEG data of the photos taken so far.
  final List<Uint8List> taken;
}

/// The countdown, "Smile!", the flash and the photos taken so far, on top
/// of the live picture.
class CountdownOverlay extends StatelessWidget {
  const CountdownOverlay({super.key, required this.state, this.filter});

  final Shooting state;

  /// The look of the photos, for the small pictures of those taken.
  final PhotoFilter? filter;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final Widget centre;
    if (state.developing) {
      centre = BoothPanel(
        key: const ValueKey('developing'),
        padding: EdgeInsets.symmetric(horizontal: 44 * u, vertical: 30 * u),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 44 * u,
              height: 44 * u,
              child: CircularProgressIndicator(
                strokeWidth: 5 * u,
                color: BoothColors.accent,
              ),
            ),
            SizedBox(width: 24 * u),
            Text('One moment…', style: TextStyle(fontSize: 34 * u)),
          ],
        ),
      );
    } else if (state.smile) {
      centre = Text(
        'Smile!',
        key: const ValueKey('smile'),
        style: TextStyle(
          fontSize: 150 * u,
          fontWeight: FontWeight.w800,
          shadows: const [Shadow(color: Colors.black87, blurRadius: 30)],
        ),
      );
    } else if (state.count != null) {
      centre = _Number(
        key: ValueKey('count-${state.shot}-${state.count}'),
        state.count!,
      );
    } else {
      centre = const SizedBox.shrink(key: ValueKey('none'));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: centre,
          ),
        ),
        if (state.shots > 1)
          Positioned(
            top: 28 * u,
            left: 0,
            right: 0,
            child: Center(
              child: BoothPanel(
                radius: 40,
                padding: EdgeInsets.symmetric(
                  horizontal: 30 * u,
                  vertical: 12 * u,
                ),
                child: Text(
                  'Photo ${state.shot} of ${state.shots}',
                  style: TextStyle(
                    fontSize: 28 * u,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        if (state.taken.isNotEmpty && state.shots > 1)
          Positioned(
            left: 28 * u,
            bottom: 28 * u,
            child: Row(
              children: [
                for (final jpeg in state.taken)
                  Padding(
                    padding: EdgeInsets.only(right: 12 * u),
                    child: Container(
                      width: 176 * u,
                      height: 99 * u,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 3 * u),
                        borderRadius: BorderRadius.circular(10 * u),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 12),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7 * u),
                        child: ColorFiltered(
                          colorFilter: ColorFilter.matrix(
                            (filter ?? photoFilters.first).flutterMatrix,
                          ),
                          child: Image.memory(
                            jpeg,
                            fit: BoxFit.cover,
                            cacheWidth: 256,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        // the flash
        if (state.flash > 0)
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('flash-${state.flash}'),
              tween: Tween(begin: 1, end: 0),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOut,
              builder: (context, value, _) => value == 0
                  ? const SizedBox.shrink()
                  : ColoredBox(color: Colors.white.withValues(alpha: value)),
            ),
          ),
      ],
    );
  }
}

/// A number of the countdown: it appears large and shrinks into place.
class _Number extends StatelessWidget {
  const _Number(this.number, {super.key});

  final int number;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Transform.scale(
        scale: 1.7 - 0.7 * t,
        child: Opacity(opacity: (t * 3).clamp(0, 1), child: child),
      ),
      child: Container(
        width: 300 * u,
        height: 300 * u,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black38,
          border: Border.all(color: Colors.white70, width: 5 * u),
        ),
        child: Text(
          '$number',
          style: TextStyle(
            fontSize: 190 * u,
            height: 1,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
