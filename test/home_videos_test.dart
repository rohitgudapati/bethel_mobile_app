import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_videos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const services = [
    ChurchService(id: 1, name: 'Sunday Worship Service', description: '', schedule: 'Every Sunday · 3:00 PM', image: ''),
    ChurchService(id: 2, name: 'Bible Study', description: '', schedule: 'Every Wednesday · 7:30 PM', image: ''),
  ];
  ChannelVideo video(String id, DateTime at, String duration, {String type = 'sermon', bool live = true, bool unsure = false}) => ChannelVideo(
        id: id,
        title: 'Video $id',
        thumbnail: '',
        published: at,
        duration: duration,
        type: type,
        liveRecording: live,
        needsLabel: unsure,
      );
  final wedStudy = DateTime(2026, 12, 2, 19, 32);

  test('a recording of a real service is “Missed it?”, named after the service', () {
    final r = pickReplay([video('a', wedStudy, '1:25:00')], services: services, events: const [], now: DateTime(2026, 12, 2, 21, 30))!;
    expect(r.label, 'MISSED IT?');
    expect(r.headline, 'Watch tonight’s Bible Study');
    final next = pickReplay([video('a', wedStudy, '1:25:00')], services: services, events: const [], now: DateTime(2026, 12, 3, 8))!;
    expect(next.headline, 'Watch last night’s Bible Study');
    final sunday = pickReplay([video('s', DateTime(2026, 12, 6, 15, 2), '2:10:00')],
        services: services, events: const [], now: DateTime(2026, 12, 6, 18))!;
    expect(sunday.headline, 'Watch today’s Sunday Worship Service');
  });

  test('a song released as a YouTube Premiere is never “Missed it?” — it is “New song”', () {
    final premiere = video('p', DateTime(2026, 12, 2, 18), '5:10', type: 'song');
    expect(pickReplay([premiere], services: services, events: const [], now: DateTime(2026, 12, 2, 19)), isNull);
    final n = pickNewVideo([premiere], now: DateTime(2026, 12, 2, 19))!;
    expect(n.label, 'NEW SONG');
    expect(n.headline, 'Video p');
    expect(n.service, isFalse);
  });

  test('a long live video at a time with no service is not “Missed it?”', () {
    final offTime = video('o', DateTime(2026, 12, 2, 10), '1:30:00');
    expect(pickReplay([offTime], services: services, events: const [], now: DateTime(2026, 12, 2, 13)), isNull);
  });

  test('a short live video at service time is not a service', () {
    final short = video('s', wedStudy, '8:00');
    expect(pickReplay([short], services: services, events: const [], now: DateTime(2026, 12, 2, 20)), isNull);
  });

  test('an event session counts as a service time', () {
    final event = ChurchEvent(
      id: 9,
      title: 'Special Meetings 2026',
      date: DateTime(2026, 12, 5, 18),
      time: '6:00 PM',
      venue: '',
      description: '',
      image: '',
      speakers: const [],
      category: 'event',
      sessions: [EventSession(title: 'Night 1', start: DateTime(2026, 12, 5, 18))],
    );
    final r = pickReplay([video('e', DateTime(2026, 12, 5, 18, 5), '1:45:00')], services: services, events: [event], now: DateTime(2026, 12, 5, 21))!;
    expect(r.headline, 'Watch tonight’s Special Meetings 2026');
  });

  test('“Missed it?” lasts 24 hours after the service ends', () {
    final v = video('a', wedStudy, '1:25:00');
    expect(pickReplay([v], services: services, events: const [], now: DateTime(2026, 12, 3, 20, 50)), isNotNull);
    expect(pickReplay([v], services: services, events: const [], now: DateTime(2026, 12, 3, 21, 0)), isNull);
  });

  test('a video still waiting for an admin’s label stays off Home', () {
    expect(pickReplay([video('u', wedStudy, '1:25:00', unsure: true)], services: services, events: const [], now: DateTime(2026, 12, 2, 21)), isNull);
    expect(pickNewVideo([video('u', DateTime(2026, 12, 2, 10), '9:00', live: false, unsure: true)], now: DateTime(2026, 12, 2, 12)), isNull);
  });

  test('new videos: each says what it is, for 3 days, never a short or a service', () {
    final now = DateTime(2026, 12, 2, 12);
    expect(pickNewVideo([video('t', DateTime(2026, 12, 1), '7:00', type: 'testimony', live: false)], now: now)!.label, 'NEW TESTIMONY');
    expect(pickNewVideo([video('m', DateTime(2026, 12, 1), '45:00', live: false)], now: now)!.label, 'NEW MESSAGE');
    expect(pickNewVideo([video('sh', DateTime(2026, 12, 2), '0:40', type: 'short', live: false)], now: now), isNull);
    expect(pickNewVideo([video('svc', DateTime(2026, 11, 29, 15), '2:00:00')], now: now), isNull);
    expect(pickNewVideo([video('old', DateTime(2026, 11, 28), '5:00', type: 'song', live: false)], now: now), isNull);
  });
}
