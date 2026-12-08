// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';

import '../booth_camera.dart';
import '../filters.dart';
import '../theme.dart';

/// What is on top of the live picture before a photo: the shutter button,
/// the choice between one photo and four, and the looks.
class StartControls extends StatelessWidget {
  const StartControls({
    super.key,
    required this.picture,
    required this.mirror,
    required this.filter,
    required this.strip,
    required this.onFilter,
    required this.onStrip,
    required this.onShutter,
    this.message,
  });

  final LivePicture picture;
  final bool mirror;
  final PhotoFilter filter;
  final bool strip;
  final ValueChanged<PhotoFilter> onFilter;
  final ValueChanged<bool> onStrip;
  final VoidCallback onShutter;

  /// A problem to show, such as a failed photo.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // darker towards the bottom, for the controls
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x66000000),
                  Color(0x00000000),
                  Color(0x99000000),
                ],
                stops: [0, 0.3, 1],
              ),
            ),
          ),
        ),
        Positioned(
          left: 32 * u,
          top: 28 * u,
          child: Row(
            children: [
              Icon(
                Icons.photo_camera_rounded,
                size: 40 * u,
                color: BoothColors.accent,
              ),
              SizedBox(width: 14 * u),
              Text(
                'Photobooth',
                style: TextStyle(
                  fontSize: 38 * u,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  shadows: const [
                    Shadow(color: Colors.black54, blurRadius: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (message != null)
          Positioned(
            top: 28 * u,
            left: 0,
            right: 0,
            child: Center(
              child: BoothPanel(
                padding: EdgeInsets.symmetric(
                  horizontal: 28 * u,
                  vertical: 14 * u,
                ),
                child: Text(
                  message!,
                  style: TextStyle(
                    fontSize: 24 * u,
                    color: BoothColors.accent2,
                  ),
                ),
              ),
            ),
          ),
        // the looks
        Positioned(
          right: 28 * u,
          top: 28 * u,
          bottom: 28 * u,
          child: Center(
            child: BoothPanel(
              padding: EdgeInsets.all(10 * u),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final f in photoFilters)
                    _FilterTile(
                      key: ValueKey('filter-${f.id}'),
                      picture: picture,
                      mirror: mirror,
                      filter: f,
                      selected: f.id == filter.id,
                      onTap: () => onFilter(f),
                    ),
                ],
              ),
            ),
          ),
        ),
        // one photo or four
        Positioned(
          left: 32 * u,
          bottom: 44 * u,
          child: BoothPanel(
            radius: 46,
            padding: EdgeInsets.all(8 * u),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeButton(
                  key: const ValueKey('mode-single'),
                  icon: Icons.crop_square_rounded,
                  label: '1 photo',
                  selected: !strip,
                  onTap: () => onStrip(false),
                ),
                _ModeButton(
                  key: const ValueKey('mode-strip'),
                  icon: Icons.grid_view_rounded,
                  label: '4 photos',
                  selected: strip,
                  onTap: () => onStrip(true),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 28 * u,
          child: Center(
            child: _Shutter(key: const ValueKey('shutter'), onTap: onShutter),
          ),
        ),
      ],
    );
  }
}

class _Shutter extends StatefulWidget {
  const _Shutter({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<_Shutter> createState() => _ShutterState();
}

class _ShutterState extends State<_Shutter> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: const Duration(milliseconds: 90),
        child: Container(
          width: 132 * u,
          height: 132 * u,
          padding: EdgeInsets.all(8 * u),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 5 * u),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 24)],
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: BoothColors.accentGradient,
            ),
            child: Icon(
              Icons.photo_camera_rounded,
              size: 54 * u,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 76 * u,
        padding: EdgeInsets.symmetric(horizontal: 26 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(38 * u),
          color: selected ? Colors.white : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 32 * u,
              color: selected ? BoothColors.background : BoothColors.text,
            ),
            SizedBox(width: 10 * u),
            Text(
              label,
              style: TextStyle(
                fontSize: 26 * u,
                fontWeight: FontWeight.w600,
                color: selected ? BoothColors.background : BoothColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small live picture with one look, and its name.
class _FilterTile extends StatelessWidget {
  const _FilterTile({
    super.key,
    required this.picture,
    required this.mirror,
    required this.filter,
    required this.selected,
    required this.onTap,
  });

  final LivePicture picture;
  final bool mirror;
  final PhotoFilter filter;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(6 * u),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 168 * u,
          height: 104 * u,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18 * u),
            border: Border.all(
              color: selected ? BoothColors.accent : Colors.white24,
              width: (selected ? 4 : 1.5) * u,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14 * u),
            child: Stack(
              fit: StackFit.expand,
              children: [
                LiveView(picture: picture, filter: filter, mirror: mirror),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 4 * u),
                    color: Colors.black54,
                    child: Text(
                      filter.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18 * u,
                        fontWeight: FontWeight.w600,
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
