import 'package:flutter/material.dart';

import '../app/theme.dart';
import 'common.dart';

/// A member's profile photo in a circle, or their initials when there is none (wireframe Z1).
class ProfilePhoto extends StatelessWidget {
  const ProfilePhoto({
    super.key,
    required this.url,
    required this.initials,
    this.size = 46,
    this.background = BethelColors.brassLight,
    this.foreground = BethelColors.forest,
    this.ring,
  });
  final String url;
  final String initials;
  final double size;
  final Color background;
  final Color foreground;

  /// A gold ring (the birthday screens).
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final inner = url.isEmpty
        ? Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: background, shape: BoxShape.circle),
            child: Text(initials,
                style: TextStyle(fontFamily: BethelFonts.display, fontSize: size * 0.37, color: foreground, height: 1)),
          )
        : ClipOval(child: BethelImage(url, width: size, height: size, decodeWidth: (size * 3).round()));
    final r = ring;
    if (r == null) return inner;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: r, shape: BoxShape.circle),
      child: inner,
    );
  }
}
