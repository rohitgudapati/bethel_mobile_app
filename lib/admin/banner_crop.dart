import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../app/theme.dart';

/// Banner editor (web admin wireframe E): crop a picture to the Home banner shape (16:9), keep
/// words inside the safe area, and check it before it goes on Home.

/// The Home banner shape.
const bannerAspect = 16 / 9;

/// The banner is saved at most this wide (sharp on 3× phone screens).
const bannerMaxWidth = 2400;

/// Words inside this part of the banner are never cut off on any phone: 8% in from each side,
/// 12% from the top and bottom.
const bannerSafeInsetX = 0.08;
const bannerSafeInsetY = 0.12;

/// Where the 16:9 frame sits on the picture. [zoom] 1 is the widest 16:9 window the picture
/// allows; [cx], [cy] are the frame's centre, as a share (0–1) of the picture's width and height.
@immutable
class BannerCrop {
  const BannerCrop({this.zoom = 1, this.cx = 0.5, this.cy = 0.5});
  final double zoom;
  final double cx;
  final double cy;

  BannerCrop copyWith({double? zoom, double? cx, double? cy}) => BannerCrop(zoom: zoom ?? this.zoom, cx: cx ?? this.cx, cy: cy ?? this.cy);

  /// The frame in picture pixels, kept inside the picture.
  Rect rectIn(Size pic) {
    var w = pic.width;
    var h = pic.height;
    if (w / h > bannerAspect) {
      w = h * bannerAspect;
    } else {
      h = w / bannerAspect;
    }
    w /= zoom;
    h /= zoom;
    final left = (cx * pic.width - w / 2).clamp(0.0, pic.width - w);
    final top = (cy * pic.height - h / 2).clamp(0.0, pic.height - h);
    return Rect.fromLTWH(left, top, w, h);
  }

  /// The same frame with its centre pulled back inside the picture (after a drag or zoom).
  BannerCrop settled(Size pic) {
    final r = rectIn(pic);
    return copyWith(cx: r.center.dx / pic.width, cy: r.center.dy / pic.height);
  }
}

/// A picture ready to crop: a smaller copy to show on screen, and the full picture's size, both
/// turned the right way up (phone photos often store their rotation separately).
typedef BannerSource = ({Uint8List preview, Size size});

/// Reads a picture for cropping. Throws a plain message when it isn't a picture.
Future<BannerSource> prepareBanner(Uint8List bytes) async {
  final r = await compute(_prepare, bytes);
  if (r == null) throw 'That file isn’t a picture we can open. Choose a JPG or PNG.';
  return (preview: r.$1, size: Size(r.$2.toDouble(), r.$3.toDouble()));
}

(Uint8List, int, int)? _prepare(Uint8List bytes) {
  final src = img.decodeImage(bytes);
  if (src == null) return null;
  final upright = img.bakeOrientation(src);
  final small = upright.width > 1600 ? img.copyResize(upright, width: 1600, interpolation: img.Interpolation.average) : upright;
  return (Uint8List.fromList(img.encodeJpg(small, quality: 82)), upright.width, upright.height);
}

/// Crops the picture to [crop] and saves it as a JPG no wider than [bannerMaxWidth].
Future<Uint8List> cropBanner(Uint8List bytes, BannerCrop crop) => compute(_crop, (bytes, crop.zoom, crop.cx, crop.cy));

Uint8List _crop((Uint8List, double, double, double) a) {
  final src = img.decodeImage(a.$1);
  if (src == null) throw 'That file isn’t a picture we can open.';
  final upright = img.bakeOrientation(src);
  final r = BannerCrop(zoom: a.$2, cx: a.$3, cy: a.$4).rectIn(Size(upright.width.toDouble(), upright.height.toDouble()));
  var out = img.copyCrop(upright, x: r.left.round(), y: r.top.round(), width: r.width.round(), height: r.height.round());
  if (out.width > bannerMaxWidth) {
    out = img.copyResize(out, width: bannerMaxWidth, height: (bannerMaxWidth / bannerAspect).round(), interpolation: img.Interpolation.average);
  }
  return Uint8List.fromList(img.encodeJpg(out, quality: 86));
}

/// How sharp the banner will be: the cropped width in picture pixels.
enum BannerSharpness { sharp, soft, tooSmall }

BannerSharpness sharpnessOf(double croppedWidth) => croppedWidth >= 1600
    ? BannerSharpness.sharp
    : croppedWidth >= 1200
        ? BannerSharpness.soft
        : BannerSharpness.tooSmall;

/// Shows the picture inside the 16:9 frame. Drag to move it, pinch or scroll (or the slider
/// below) to zoom. With [interactive] false it's a plain preview of the crop.
class BannerCropper extends StatefulWidget {
  const BannerCropper({super.key, required this.source, required this.crop, this.onChanged, this.interactive = true, this.showSafeArea = true, this.radius = 16});
  final BannerSource source;
  final BannerCrop crop;
  final ValueChanged<BannerCrop>? onChanged;
  final bool interactive;
  final bool showSafeArea;
  final double radius;

  @override
  State<BannerCropper> createState() => _BannerCropperState();
}

class _BannerCropperState extends State<BannerCropper> {
  BannerCrop _start = const BannerCrop();

  void _set(BannerCrop c) => widget.onChanged?.call(c.copyWith(zoom: c.zoom.clamp(1.0, 4.0)).settled(widget.source.size));

  @override
  Widget build(BuildContext context) {
    final pic = widget.source.size;
    return AspectRatio(
      aspectRatio: bannerAspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: LayoutBuilder(builder: (context, box) {
          final r = widget.crop.rectIn(pic);
          final scale = box.maxWidth / r.width;
          final image = Positioned(
            left: -r.left * scale,
            top: -r.top * scale,
            width: pic.width * scale,
            height: pic.height * scale,
            child: Image.memory(widget.source.preview, fit: BoxFit.fill, gaplessPlayback: true),
          );
          final frame = Stack(clipBehavior: Clip.hardEdge, children: [
            image,
            if (widget.showSafeArea) const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _SafeAreaPainter()))),
            if (widget.showSafeArea)
              Positioned(
                left: box.maxWidth * bannerSafeInsetX,
                top: 6,
                child: const IgnorePointer(
                  child: Text('KEEP WORDS INSIDE', style: TextStyle(fontSize: 10, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: Colors.white, shadows: [Shadow(blurRadius: 4)])),
                ),
              ),
          ]);
          if (!widget.interactive) return frame;
          return Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) _set(widget.crop.copyWith(zoom: widget.crop.zoom * (1 - e.scrollDelta.dy / 600)));
            },
            child: GestureDetector(
              onScaleStart: (_) => _start = widget.crop,
              onScaleUpdate: (d) {
                // A drag moves the picture under the frame: the frame's centre moves the other way.
                final dx = -d.focalPointDelta.dx / scale / pic.width;
                final dy = -d.focalPointDelta.dy / scale / pic.height;
                _set(widget.crop.copyWith(zoom: d.scale == 1 ? widget.crop.zoom : _start.zoom * d.scale, cx: widget.crop.cx + dx, cy: widget.crop.cy + dy));
              },
              child: MouseRegion(cursor: SystemMouseCursors.grab, child: frame),
            ),
          );
        }),
      ),
    );
  }
}

class _SafeAreaPainter extends CustomPainter {
  const _SafeAreaPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(size.width * bannerSafeInsetX, size.height * bannerSafeInsetY, size.width * (1 - bannerSafeInsetX), size.height * (1 - bannerSafeInsetY));
    final shade = Paint()..color = const Color(0x33000000);
    // Dim the edges that some phones cut off.
    canvas.drawPath(Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)), shade);
    final dash = Paint()
      ..color = const Color(0xE6FFFFFF)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    void dashed(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += 10) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + 5, len), dash);
      }
    }

    dashed(r.topLeft, r.topRight);
    dashed(r.topRight, r.bottomRight);
    dashed(r.bottomRight, r.bottomLeft);
    dashed(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// One check in "Before you publish".
class BannerCheck extends StatelessWidget {
  const BannerCheck({super.key, required this.state, required this.title, required this.detail});

  /// 'ok', 'warn' or 'stop'.
  final String state;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final (icon, color) = switch (state) {
      'ok' => (Icons.check_rounded, t.colorScheme.primary),
      'warn' => (Icons.warning_amber_rounded, tk.brassText),
      _ => (Icons.error_outline_rounded, tk.error),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(7)),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.textTheme.titleSmall),
            Text(detail, style: t.textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}
