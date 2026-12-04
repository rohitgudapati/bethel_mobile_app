import 'package:bethelprayerhouse/songs/lyrics_view.dart';
import 'package:bethelprayerhouse/songs/stanzas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitStanzas', () {
    test('a song without labels: an empty line separates verses (as before)', () {
      expect(splitStanzas('Amazing grace\nhow sweet\n\nTwas grace\nthat taught\n\nThrough many'), [
        'Amazing grace\nhow sweet',
        'Twas grace\nthat taught',
        'Through many',
      ]);
    });

    test('a numbered song: a stray empty line inside verse 1 does not start a new verse', () {
      const text = '1. Joy to the world\nthe Lord is come\n\nlet earth receive her King\n\nChorus: And heaven and nature sing\n\n2. Joy to the earth';
      expect(splitStanzas(text), [
        '1. Joy to the world\nthe Lord is come\nlet earth receive her King',
        'Chorus: And heaven and nature sing',
        '2. Joy to the earth',
      ]);
    });

    test('Telugu pallavi labels count as labels', () {
      const text = 'పల్లవి: యేసు నామము\n\nమధురము\n\n1. ఆకాశము';
      expect(splitStanzas(text), ['పల్లవి: యేసు నామము\nమధురము', '1. ఆకాశము']);
    });

    test('Windows line breaks and lines holding only spaces are cleaned', () {
      expect(splitStanzas('Silent night\r\nholy night\r\n   \r\nAll is calm\r\n'), ['Silent night\nholy night', 'All is calm']);
    });

    test('double-spaced paste: one empty line is spacing, a bigger gap separates stanzas', () {
      const text = 'Line one\n\nLine two\n\nLine three\n\n\nLine four\n\nLine five\n\nLine six';
      expect(splitStanzas(text), ['Line one\nLine two\nLine three', 'Line four\nLine five\nLine six']);
    });

    test('double-spaced paste with no bigger gap stays one stanza', () {
      expect(splitStanzas('A\n\nB\n\nC\n\nD'), ['A\nB\nC\nD']);
    });

    test('invisible characters go; Telugu joiners stay', () {
      expect(cleanLyrics('Holy​ holy﻿ holy'), 'Holy holy holy');
      expect(cleanLyrics('క్‌ష'), 'క్‌ష');
    });

    test('empty lyrics have no stanzas', () {
      expect(splitStanzas('  \n \n'), isEmpty);
    });
  });

  testWidgets('LyricsView adds "Verse 1, 2" only to songs without their own labels', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LyricsView(text: 'One\nline\n\nTwo\nlines', telugu: false))));
    expect(find.text('Verse 1'), findsOneWidget);
    expect(find.text('Verse 2'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LyricsView(text: '1. One\n\nstray\n\n2. Two', telugu: false))));
    expect(find.textContaining('Verse'), findsNothing);
    expect(find.text('1. One\nstray'), findsOneWidget);
  });
}
