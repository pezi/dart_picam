// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';

import '../photo_processor.dart';
import '../theme.dart';

/// The finished photo with the choice what to do with it.
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({
    super.key,
    required this.photo,
    required this.mailReady,
    required this.onSend,
    required this.onRetake,
    required this.onDone,
  });

  final BoothPhoto photo;

  /// Whether a mail account is set up.
  final bool mailReady;
  final VoidCallback onSend;
  final VoidCallback onRetake;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final screen = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return ColoredBox(
      color: BoothColors.background,
      child: Padding(
        padding: EdgeInsets.all(36 * u),
        child: Row(
          children: [
            Expanded(
              child: Center(
                child: PhotoCard(
                  photo: photo,
                  cacheWidth: (screen.width * ratio).round(),
                ),
              ),
            ),
            SizedBox(width: 36 * u),
            SizedBox(
              width: 380 * u,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Looking good!',
                    style: TextStyle(
                      fontSize: 44 * u,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 8 * u),
                  Text(
                    mailReady
                        ? 'Send the photo to your e-mail address.'
                        : 'Sending by e-mail is not set up on this photobooth.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22 * u, color: BoothColors.dim),
                  ),
                  SizedBox(height: 36 * u),
                  BoothButton(
                    key: const ValueKey('send'),
                    label: 'Send by e-mail',
                    icon: Icons.mail_outline_rounded,
                    primary: true,
                    onPressed: mailReady ? onSend : null,
                  ),
                  SizedBox(height: 18 * u),
                  BoothButton(
                    key: const ValueKey('retake'),
                    label: 'Take it again',
                    icon: Icons.refresh_rounded,
                    onPressed: onRetake,
                  ),
                  SizedBox(height: 18 * u),
                  BoothButton(
                    key: const ValueKey('done'),
                    label: 'Done',
                    icon: Icons.check_rounded,
                    onPressed: onDone,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The photo as a print with rounded corners and a shadow.
class PhotoCard extends StatelessWidget {
  const PhotoCard({super.key, required this.photo, required this.cacheWidth});

  final BoothPhoto photo;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22 * u),
        boxShadow: [
          BoxShadow(
            color: Colors.black87,
            blurRadius: 40 * u,
            offset: Offset(0, 14 * u),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22 * u),
        child: Image.memory(
          photo.jpeg,
          fit: BoxFit.contain,
          cacheWidth: cacheWidth,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}
