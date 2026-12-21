// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart' as kit;

import 'filters.dart';

export 'package:picam_demo_kit/picam_demo_kit.dart' show LivePicture;

/// Shows a [kit.LivePicture], cropped to fill its box, optionally mirrored and
/// with a [filter].
class LiveView extends StatelessWidget {
  const LiveView({
    super.key,
    required this.picture,
    this.filter,
    this.mirror = true,
  });

  final kit.LivePicture picture;
  final PhotoFilter? filter;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    final effect = filter;
    return kit.LiveView(
      picture: picture,
      mirror: mirror,
      colorFilter: effect == null || effect.isIdentity
          ? null
          : ColorFilter.matrix(effect.flutterMatrix),
    );
  }
}
