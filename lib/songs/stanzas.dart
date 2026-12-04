/// How song lyrics are split into stanzas (verses, refrains), in one place for the lyrics
/// page, the projector (Present) and the admin preview, so all three always agree.
///
/// Lyrics come from many places (typed on a phone, pasted from Word, WhatsApp, a website)
/// and often carry stray blank lines. The rules:
/// 1. Clean-up: Windows line breaks, non-breaking spaces, tabs, invisible characters, and
///    lines that only hold spaces (they count as empty).
/// 2. A song that labels its stanzas ("1.", "2.", "Chorus:", "Pallavi:", "పల్లవి:") starts a
///    new stanza **only at a label**. A blank line elsewhere stays inside the stanza.
/// 3. Double-spaced paste (a blank line after nearly every line): one blank line is just
///    spacing; a bigger gap (two or more blank lines) separates stanzas.
/// 4. Otherwise (no labels, normal spacing) a blank line separates stanzas, as before.
library;

final _numbered = RegExp(r'^\s*\d+\s*[.)]');
final _refrain = RegExp(
    r'^\s*(pallavi|anupallavi|a\.?\s*p\.?|chorus|refrain|పల్లవి|అనుపల్లవి|అ\.?\s*ప\.?)\s*:',
    caseSensitive: false);

/// Whether a stanza starts with a verse number ("1.") or a refrain label ("Chorus:").
bool isLabelled(String stanza) => _numbered.hasMatch(stanza) || _refrain.hasMatch(stanza);

/// Whether a stanza is a refrain (chorus / pallavi).
bool isRefrain(String stanza) => _refrain.hasMatch(stanza);

/// Tidies lyrics as typed or pasted. Keeps Telugu joiners (U+200C, U+200D): they change how
/// Telugu letters join, so removing them would change the words.
String cleanLyrics(String text) {
  final t = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp('[   \t]'), ' ') // non-breaking spaces, tabs
      .replaceAll(RegExp('[​⁠﻿­]'), '') // zero-width space, word joiner, BOM, soft hyphen
      .replaceAll(' ', '\n')
      .replaceAll(' ', '\n\n');
  final lines = [for (final l in t.split('\n')) l.trimRight()];
  // Lines holding only spaces are empty lines.
  return [for (final l in lines) l.trim().isEmpty ? '' : l].join('\n').trim();
}

/// The song's stanzas, in order (see the rules at the top of this file).
List<String> splitStanzas(String text) {
  final clean = cleanLyrics(text);
  if (clean.isEmpty) return const [];

  // Blocks separated by blank lines, with how many blank lines came before each.
  final blocks = <({List<String> lines, int gap})>[];
  var current = <String>[];
  var gap = 0, blanks = 0;
  for (final line in clean.split('\n')) {
    if (line.isEmpty) {
      blanks++;
      continue;
    }
    if (blanks > 0 && current.isNotEmpty) {
      blocks.add((lines: current, gap: gap));
      current = <String>[];
      gap = blanks;
    }
    blanks = 0;
    current.add(line);
  }
  if (current.isNotEmpty) blocks.add((lines: current, gap: gap));

  String join(Iterable<List<String>> group) => [for (final b in group) b.join('\n')].join('\n');

  // Rule 2: labelled songs start a stanza only at a label.
  final labelled = blocks.any((b) => isLabelled(b.lines.first));
  if (labelled) {
    final out = <List<List<String>>>[];
    for (final b in blocks) {
      if (out.isEmpty || isLabelled(b.lines.first)) {
        out.add([b.lines]);
      } else {
        out.last.add(b.lines);
      }
    }
    return [for (final g in out) join(g)];
  }

  // Rule 3: double-spaced paste.
  final singles = blocks.where((b) => b.lines.length == 1).length;
  final doubleSpaced = blocks.length >= 4 && singles >= blocks.length * 0.7;
  if (doubleSpaced) {
    final out = <List<List<String>>>[];
    for (final b in blocks) {
      if (out.isEmpty || b.gap >= 2) {
        out.add([b.lines]);
      } else {
        out.last.add(b.lines);
      }
    }
    return [for (final g in out) join(g)];
  }

  // Rule 4: a blank line separates stanzas.
  return [for (final b in blocks) b.lines.join('\n')];
}
