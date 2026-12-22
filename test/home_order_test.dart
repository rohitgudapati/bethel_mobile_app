import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Sunday Dec 6, 2026; service at 3:00 PM.
  DateTime sun(int h, [int m = 0]) => DateTime(2026, 12, 6, h, m);
  final service = sun(15);
  List<HomeSection> order(HomeSignals s) => orderHome(s);

  test('Sunday 2:40 PM: starting soon goes above the verse, then the final day', () {
    final o = order(HomeSignals(now: sun(14, 40), nextStart: service, triviaTotal: 5, plan: PlanStatus.today));
    expect(o.take(4), [HomeSection.startingSoon, HomeSection.verse, HomeSection.finalDay, HomeSection.trivia]);
    expect(o.indexOf(HomeSection.planToday), o.indexOf(HomeSection.thisWeek) + 1, reason: 'the reading plan sits under This week');
    expect(o, isNot(contains(HomeSection.leaderboard)), reason: 'on Sunday the leaderboard is the final-day card');
  });

  test('a quick poll sits with today’s items, never for guests', () {
    final o = order(HomeSignals(now: sun(10), poll: true, eventToday: true, triviaTotal: 5));
    expect(o.indexOf(HomeSection.poll), o.indexOf(HomeSection.eventToday) + 1);
    expect(o.indexOf(HomeSection.poll), lessThan(o.indexOf(HomeSection.trivia)));
    expect(order(HomeSignals(now: sun(10), poll: true, guest: true)), isNot(contains(HomeSection.poll)));
  });

  test('more than an hour before, no starting-soon card', () {
    expect(order(HomeSignals(now: sun(13, 30), nextStart: service)).first, HomeSection.verse);
  });

  test('Sunday 3:10 PM: live takes first place', () {
    final o = order(HomeSignals(now: sun(15, 10), live: true, nextStart: service, triviaTotal: 5));
    expect(o.first, HomeSection.live);
    expect(o, isNot(contains(HomeSection.startingSoon)));
    expect(o, isNot(contains(HomeSection.replay)));
  });

  test('Sunday 7 PM: the replay sits right under the verse', () {
    final o = order(HomeSignals(now: sun(19), lastStreamEnded: sun(17, 12), triviaTotal: 5, triviaDone: 2));
    expect(o.take(4), [HomeSection.verse, HomeSection.replay, HomeSection.finalDay, HomeSection.trivia]);
  });

  test('the replay disappears 24 hours after the stream ended', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 7, 17, 30), lastStreamEnded: sun(17, 12)));
    expect(o, isNot(contains(HomeSection.replay)));
  });

  test('Monday: last week’s winners under the verse, no weekly leaderboard further down', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 7, 7, 30), triviaTotal: 5, plan: PlanStatus.today));
    expect(o.take(3), [HomeSection.verse, HomeSection.lastWeekWinners, HomeSection.trivia]);
    expect(o, isNot(contains(HomeSection.leaderboard)));
  });

  test('ordinary weekday morning', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 9, 8), triviaTotal: 5, plan: PlanStatus.today));
    expect(o, [
      HomeSection.verse,
      HomeSection.trivia,
      HomeSection.thisWeek,
      HomeSection.planToday,
      HomeSection.playlists,
      HomeSection.needPrayer,
      HomeSection.leaderboard,
    ]);
  });

  test('weekday evening, everything done: done row at the bottom', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 9, 21), triviaTotal: 5, triviaDone: 5, plan: PlanStatus.done));
    expect(o, [HomeSection.verse, HomeSection.thisWeek, HomeSection.playlists, HomeSection.needPrayer, HomeSection.leaderboard, HomeSection.doneToday]);
  });

  test('event today and behind on reading', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 5, 11), eventToday: true, triviaTotal: 5, plan: PlanStatus.behind));
    expect(o.take(4), [HomeSection.verse, HomeSection.eventToday, HomeSection.trivia, HomeSection.planBehind]);
  });

  test('guest: trivia stays (sign in to play), no final day or done row, start a plan last', () {
    final o = order(HomeSignals(now: sun(19), guest: true, triviaTotal: 5));
    expect(o, isNot(contains(HomeSection.finalDay)));
    expect(o, contains(HomeSection.trivia));
    expect(o, isNot(contains(HomeSection.leaderboard)), reason: 'guests can’t play, so no board');
    expect(o.last, HomeSection.planStart);
  });

  test('a plan that starts later sits with the browse sections', () {
    final o = order(HomeSignals(now: DateTime(2026, 12, 9, 8), plan: PlanStatus.waiting));
    expect(o.indexOf(HomeSection.planToday), greaterThan(o.indexOf(HomeSection.thisWeek)));
  });

  group('Version 6 top card', () {
    test('a quiet weekday: the verse leads, the next service sits right under it', () {
      final o = order(HomeSignals(now: DateTime(2026, 12, 8, 8), hasNext: true, triviaTotal: 5));
      expect(o.take(3), [HomeSection.verse, HomeSection.nextUp, HomeSection.trivia]);
    });
    test('only one top card: starting soon wins over the next service', () {
      final o = order(HomeSignals(now: sun(14, 40), nextStart: service, hasNext: true));
      expect(o.first, HomeSection.startingSoon);
      expect(o, isNot(contains(HomeSection.nextUp)));
    });
    test('live wins over everything', () {
      final o = order(HomeSignals(now: sun(15, 10), live: true, hasNext: true, onlineStart: sun(15, 30)));
      expect(o.where((s) => [HomeSection.live, HomeSection.joinOnline, HomeSection.startingSoon, HomeSection.nextUp, HomeSection.onlineToday].contains(s)),
          [HomeSection.live]);
    });
    test('coming up sits after the reading plan, before YouTube', () {
      final o = order(HomeSignals(now: DateTime(2026, 12, 8, 8), hasNext: true, comingUp: true, plan: PlanStatus.today));
      expect(o.indexOf(HomeSection.comingUp), o.indexOf(HomeSection.planToday) + 1);
      expect(o.indexOf(HomeSection.playlists), o.indexOf(HomeSection.comingUp) + 1);
    });
    test('no next service known: the verse leads', () {
      expect(order(HomeSignals(now: DateTime(2026, 12, 8, 8))).first, HomeSection.verse);
    });
  });

  group('Bible study on Zoom (Wednesday 7:30 PM)', () {
    final start = DateTime(2026, 12, 9, 19, 30);
    test('Wednesday morning and afternoon: the verse first, “Bible study tonight” right under it', () {
      for (final h in [8, 13, 18]) {
        final o = order(HomeSignals(now: DateTime(2026, 12, 9, h), onlineStart: start, triviaTotal: 5, hasNext: true));
        expect(o.take(3), [HomeSection.verse, HomeSection.onlineToday, HomeSection.trivia], reason: '$h:00');
        expect(o, isNot(contains(HomeSection.nextUp)));
      }
    });
    test('the Bible study card goes above the verse an hour before', () {
      final o = order(HomeSignals(now: DateTime(2026, 12, 9, 18, 30), onlineStart: start, hasNext: true));
      expect(o.take(2), [HomeSection.onlineToday, HomeSection.verse]);
      expect(o, isNot(contains(HomeSection.nextUp)));
      expect(order(HomeSignals(now: DateTime(2026, 12, 9, 18, 29), onlineStart: start)).take(2), [HomeSection.verse, HomeSection.onlineToday]);
    });
    test('from 7:00 PM: “Join on Zoom” goes first', () {
      final o = order(HomeSignals(now: DateTime(2026, 12, 9, 19, 0), onlineStart: start));
      expect(o.first, HomeSection.joinOnline);
      expect(o, isNot(contains(HomeSection.onlineToday)));
    });
    test('during the study it stays first, until 9:00 PM', () {
      expect(order(HomeSignals(now: DateTime(2026, 12, 9, 20, 45), onlineStart: start)).first, HomeSection.joinOnline);
      final after = order(HomeSignals(now: DateTime(2026, 12, 9, 21, 5), onlineStart: start));
      expect(after, isNot(contains(HomeSection.joinOnline)));
      expect(after, isNot(contains(HomeSection.onlineToday)));
    });
  });

  test('no trivia published: no trivia card', () {
    expect(order(HomeSignals(now: DateTime(2026, 12, 9, 8))), isNot(contains(HomeSection.trivia)));
  });

  test('Wednesday: an in-person service earlier today comes before the evening online meeting', () {
    DateTime wed(int h, [int m = 0]) => DateTime(2026, 12, 2, h, m);
    final sisters = wed(12), bible = wed(19, 30);
    expect(order(HomeSignals(now: wed(9), nextStart: sisters, onlineStart: bible, hasNext: true)).take(2), [HomeSection.verse, HomeSection.nextUp]);
    expect(order(HomeSignals(now: wed(11, 30), nextStart: sisters, onlineStart: bible, hasNext: true)).first, HomeSection.startingSoon);
    expect(order(HomeSignals(now: wed(12, 30), nextStart: sisters, onlineStart: bible, hasNext: true)).take(2), [HomeSection.verse, HomeSection.onlineToday]);
    expect(order(HomeSignals(now: wed(19, 10), nextStart: null, onlineStart: bible, hasNext: true)).first, HomeSection.joinOnline);
  });

  group('event banner on the event’s days (Special Meetings)', () {
    DateTime fri(int h, [int m = 0]) => DateTime(2026, 12, 4, h, m);
    test('until 11 AM the verse is on top, the banner right under it', () {
      final o = order(HomeSignals(now: fri(9), banner: BannerPhase.during, hasNext: true));
      expect(o.take(2), [HomeSection.verse, HomeSection.eventBanner]);
      expect(o, isNot(contains(HomeSection.nextUp)));
    });
    test('from 11 AM the banner goes above the verse', () {
      expect(order(HomeSignals(now: fri(11), banner: BannerPhase.during)).take(2), [HomeSection.eventBanner, HomeSection.verse]);
      expect(order(HomeSignals(now: fri(18), banner: BannerPhase.during)).take(2), [HomeSection.eventBanner, HomeSection.verse]);
    });
    test('while it streams the banner leads at any hour and is the live card', () {
      final o = order(HomeSignals(now: fri(10), banner: BannerPhase.during, live: true));
      expect(o.take(2), [HomeSection.eventBanner, HomeSection.verse]);
      expect(o, isNot(contains(HomeSection.live)));
    });
    test('before the event’s days the banner sits under the verse', () {
      final o = order(HomeSignals(now: fri(15), banner: BannerPhase.before, hasNext: true));
      expect(o.take(3), [HomeSection.verse, HomeSection.nextUp, HomeSection.eventBanner]);
    });
  });

  test('a new song sits with today’s cards, after Missed it?', () {
    final o = order(HomeSignals(now: sun(19), lastStreamEnded: sun(17, 12), newVideo: true));
    expect(o.take(3), [HomeSection.verse, HomeSection.replay, HomeSection.newVideo]);
  });
}
