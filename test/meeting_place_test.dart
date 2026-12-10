import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

ChurchService s({String where = '', String platform = '', String joinUrl = '', String phone = '', String pin = ''}) =>
    ChurchService(id: 1, name: 'Meeting', description: '', image: '', where: where, platform: platform, joinUrl: joinUrl, phone: phone, pin: pin);

/// Where a meeting happens, and what members tap to join.
void main() {
  test('phone meetings: call to join, with the access code dialled after the number', () {
    final call = s(where: 'phone', phone: '+1 (630) 555-0142', pin: '482913#');
    expect(call.isPhone, isTrue);
    expect(call.isRemote, isTrue);
    expect(call.placeLabel, 'By phone');
    expect(call.joinLabel, 'Call to join');
    expect(call.joinTarget, 'tel:+16305550142,,482913#');
    expect(call.placeTag, 'Phone');
    expect(s(where: 'phone').canJoin, isFalse, reason: 'no number: the leader calls everyone');
  });

  test('online meetings on any app; the link is optional', () {
    final meet = s(where: 'online', platform: 'meet', joinUrl: 'https://meet.google.com/abc');
    expect(meet.joinLabel, 'Join on Google Meet');
    expect(meet.placeLabel, 'Online · Google Meet');
    expect(meet.canJoin, isTrue);
    final noLink = s(where: 'online', platform: 'whatsapp');
    expect(noLink.isOnline, isTrue);
    expect(noLink.canJoin, isFalse);
    expect(noLink.joinDetails, contains('link shared before it starts'));
  });

  test('older entries: a link means Zoom online; no link means at church', () {
    expect(s(joinUrl: 'https://zoom.us/j/1').joinLabel, 'Join on Zoom');
    expect(s(joinUrl: 'https://zoom.us/j/1').isOnline, isTrue);
    expect(s().isRemote, isFalse);
    expect(s().placeLabel, 'At church');
    expect(s(where: 'both', joinUrl: 'https://zoom.us/j/1').placeLabel, 'At church and on Zoom');
  });
}
