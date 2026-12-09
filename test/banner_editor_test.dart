import 'dart:ui';

import 'package:bethelprayerhouse/admin/banner_crop.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Banner editor: the crop frame always stays inside the picture, sharpness is judged on the
/// cropped width, and drafts never show on Home.
void main() {
  test('the frame is the widest 16:9 window at zoom 1, and stays inside the picture', () {
    const pic = Size(4000, 3000);
    final r = const BannerCrop().rectIn(pic);
    expect(r.width, 4000);
    expect(r.height, closeTo(2250, 0.01));
    expect(r.top, closeTo(375, 0.01), reason: 'centred');
    final edge = const BannerCrop(zoom: 2, cx: 0, cy: 1).rectIn(pic);
    expect(edge.left, 0);
    expect(edge.bottom, closeTo(3000, 0.01));
    expect(edge.width, 2000);
    final settled = const BannerCrop(zoom: 2, cx: -1, cy: 5).settled(pic);
    expect(settled.cx, closeTo(0.25, 0.001));
  });

  test('sharpness: 1600 px or more is sharp, smaller is soft, under 1200 too small', () {
    expect(sharpnessOf(2400), BannerSharpness.sharp);
    expect(sharpnessOf(1400), BannerSharpness.soft);
    expect(sharpnessOf(900), BannerSharpness.tooSmall);
  });

  test('a draft banner never shows on Home', () {
    final e = ChurchEvent(id: 1, title: 'Christmas', date: DateTime(2026, 12, 25), time: '', venue: '', description: '', image: '', banner: 'x.jpg', draft: true);
    expect(e.bannerVisible(DateTime(2026, 12, 20)), isFalse);
    expect(e.withBannerHidden(false).draft, isTrue, reason: 'copies keep the draft flag');
  });
}
