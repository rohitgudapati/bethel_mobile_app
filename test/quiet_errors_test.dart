import 'package:bethelprayerhouse/app/log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a recovered error is kept and handed to crash reporting, not lost', () {
    final seen = <String>[];
    quietErrorHook = (where, error, stack) => seen.add('$where $error');
    addTearDown(() => quietErrorHook = null);
    logQuietly('songs:12', StateError('offline'));
    expect(seen, ['songs:12 Bad state: offline']);
    expect(recentQuietErrors.last, contains('[songs:12] Bad state: offline'));
  });

  test('only the last 50 are kept, and a failing reporter never breaks the app', () {
    quietErrorHook = (_, __, ___) => throw Exception('reporter down');
    addTearDown(() => quietErrorHook = null);
    for (var i = 0; i < 60; i++) {
      logQuietly('x', i);
    }
    expect(recentQuietErrors, hasLength(50));
    expect(recentQuietErrors.last, endsWith('[x] 59'));
  });
}
