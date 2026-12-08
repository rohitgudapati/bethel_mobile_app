import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../bible/bible_text.dart';

/// Notes keep their formatting as light marks in plain text, so they stay readable anywhere
/// (a share, an export, an old app build): **bold**, *italic*, "- " bullets and "1. " numbered
/// lists. The editor shows the marks small and faint and styles the words between them.
/// Bible references ("John 3:16", "1 John 4:4–6") are found in the text and become links.

/// A Bible reference found in a note: where it is, and what it points to.
typedef FoundRef = ({int start, int end, String text, BibleRef ref});

final _refFinder = RegExp(r'\b((?:[1-3]\s?)?[A-Z][a-z]+(?:\s(?:of\s)?[A-Z][a-z]+)?)\s(\d{1,3})[:.](\d{1,3})(?:\s?[-–]\s?(\d{1,3}))?');

/// Every reference in [text] that names a real book, chapter and verse.
List<FoundRef> findRefs(String text) {
  final out = <FoundRef>[];
  for (final m in _refFinder.allMatches(text)) {
    final whole = m.group(0)!;
    // "Read John 3:16": the words before the book aren't part of it; try without them.
    var start = m.start;
    var t = whole;
    while (true) {
      final r = parseBibleRef(t);
      if (r != null) {
        out.add((start: start, end: m.end, text: t, ref: r));
        break;
      }
      final space = t.indexOf(' ');
      if (space < 0 || !RegExp(r'^[1-3]?\s?[A-Za-z]').hasMatch(t.substring(space + 1))) break;
      start += space + 1;
      t = t.substring(space + 1);
    }
  }
  return out;
}

/// Where the line holding [offset] starts.
int _lineStart(String text, int offset) => offset <= 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;

/// The reference the cursor at [offset] is in (or touching), or null.
FoundRef? refAt(String text, int offset) {
  for (final r in findRefs(text)) {
    if (offset >= r.start && offset <= r.end) return r;
  }
  return null;
}

final _bullet = RegExp(r'^(\s*)([-•])\s');
final _numbered = RegExp(r'^(\s*)(\d{1,3})\.\s');

/// The note without its marks, for lists and previews.
String plainNote(String body) => body
    .split('\n')
    .map((l) => l.replaceFirstMapped(_bullet, (m) => '${m[1]}• ').replaceAll('**', '').replaceAllMapped(RegExp(r'(?<!\*)\*(?!\*)'), (_) => ''))
    .join('\n');

/// The note editor's text: shows the marks faint and the words styled, and references as links.
class NoteTextController extends TextEditingController {
  NoteTextController({super.text});

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = style ?? const TextStyle();
    final faint = base.copyWith(color: base.color?.withValues(alpha: 0.35), fontSize: (base.fontSize ?? 17) * 0.8);
    final refs = findRefs(text);
    final spans = <InlineSpan>[];
    final lines = text.split('\n');
    var offset = 0;
    for (var li = 0; li < lines.length; li++) {
      final line = lines[li];
      var rest = line;
      var at = offset;
      // List marks at the start of the line.
      final b = _bullet.firstMatch(line) ?? _numbered.firstMatch(line);
      if (b != null) {
        spans.add(TextSpan(text: line.substring(0, b.end), style: base.copyWith(color: BethelColors.brass, fontWeight: FontWeight.w700)));
        rest = line.substring(b.end);
        at = offset + b.end;
      }
      spans.addAll(_inline(rest, at, base, faint, refs));
      if (li < lines.length - 1) spans.add(TextSpan(text: '\n', style: base));
      offset += line.length + 1;
    }
    return TextSpan(style: base, children: spans);
  }

  /// Bold, italic and references inside one line. [at]: where the line starts in the whole text.
  List<InlineSpan> _inline(String s, int at, TextStyle base, TextStyle faint, List<FoundRef> refs) {
    final out = <InlineSpan>[];
    var bold = false, italic = false;
    var i = 0;
    final buf = StringBuffer();
    var bufStart = 0;
    void flush() {
      if (buf.isEmpty) return;
      final chunk = buf.toString();
      var st = base;
      if (bold) st = st.copyWith(fontWeight: FontWeight.w700);
      if (italic) st = st.copyWith(fontStyle: FontStyle.italic);
      // Split the chunk around references, which are underlined in brass.
      var p = 0;
      for (final r in refs) {
        final rs = r.start - (at + bufStart), re = r.end - (at + bufStart);
        if (re <= p || rs >= chunk.length) continue;
        final a = rs.clamp(p, chunk.length), z = re.clamp(p, chunk.length);
        if (a > p) out.add(TextSpan(text: chunk.substring(p, a), style: st));
        out.add(TextSpan(
          text: chunk.substring(a, z),
          style: st.copyWith(
            color: BethelColors.forest,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.underline,
            decorationColor: BethelColors.brass,
          ),
        ));
        p = z;
      }
      if (p < chunk.length) out.add(TextSpan(text: chunk.substring(p), style: st));
      buf.clear();
    }

    while (i < s.length) {
      if (s.startsWith('**', i)) {
        flush();
        out.add(TextSpan(text: '**', style: faint));
        bold = !bold;
        i += 2;
        bufStart = i;
      } else if (s[i] == '*') {
        flush();
        out.add(TextSpan(text: '*', style: faint));
        italic = !italic;
        i += 1;
        bufStart = i;
      } else {
        if (buf.isEmpty) bufStart = i;
        buf.write(s[i]);
        i++;
      }
    }
    flush();
    return out;
  }
}

// ------------------------------------------------------------ toolbar actions

/// Wraps the selection in [mark] (** or *), or removes the marks if it's wrapped already.
/// With no selection, puts a pair of marks at the cursor and the cursor between them.
void toggleWrap(TextEditingController c, String mark) {
  final sel = c.selection;
  final text = c.text;
  if (!sel.isValid) return;
  final start = sel.start, end = sel.end;
  final before = text.substring(0, start), inside = text.substring(start, end), after = text.substring(end);
  if (before.endsWith(mark) && after.startsWith(mark) && (mark != '*' || (!before.endsWith('**') && !after.startsWith('**')))) {
    c.value = TextEditingValue(
      text: before.substring(0, before.length - mark.length) + inside + after.substring(mark.length),
      selection: TextSelection(baseOffset: start - mark.length, extentOffset: end - mark.length),
    );
    return;
  }
  c.value = TextEditingValue(
    text: '$before$mark$inside$mark$after',
    selection: inside.isEmpty
        ? TextSelection.collapsed(offset: start + mark.length)
        : TextSelection(baseOffset: start + mark.length, extentOffset: end + mark.length),
  );
}

/// Turns the selected lines (or the cursor's line) into a bullet or numbered list, or back.
void toggleList(TextEditingController c, {required bool numbered}) {
  final text = c.text;
  final sel = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: text.length);
  final lineStart = _lineStart(text, sel.start);
  var lineEnd = text.indexOf('\n', sel.end);
  if (lineEnd < 0) lineEnd = text.length;
  final lines = text.substring(lineStart, lineEnd).split('\n');
  final want = numbered ? _numbered : _bullet;
  final allListed = lines.every((l) => want.hasMatch(l));
  var n = 0;
  final changed = [
    for (final l in lines)
      () {
        final bare = l.replaceFirst(_bullet, '').replaceFirst(_numbered, '');
        if (allListed) return bare;
        n++;
        return numbered ? '$n. $bare' : '- $bare';
      }(),
  ].join('\n');
  final newText = text.replaceRange(lineStart, lineEnd, changed);
  c.value = TextEditingValue(text: newText, selection: TextSelection.collapsed(offset: lineStart + changed.length));
}

/// After the person pressed Enter on a list line: continue the list (- or the next number);
/// Enter on an empty list line ends the list. Returns true if it changed the text.
bool continueList(TextEditingController c, String before) {
  final text = c.text;
  final sel = c.selection;
  if (!sel.isCollapsed || text.length != before.length + 1 || sel.start < 1 || text[sel.start - 1] != '\n') return false;
  final prevEnd = sel.start - 1;
  final prevStart = _lineStart(text, prevEnd);
  final prev = text.substring(prevStart, prevEnd);
  final b = _bullet.firstMatch(prev), n = _numbered.firstMatch(prev);
  final m = b ?? n;
  if (m == null) return false;
  if (prev.substring(m.end).trim().isEmpty) {
    // An empty list line: end the list there.
    final t = text.replaceRange(prevStart, sel.start, '');
    c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: prevStart));
    return true;
  }
  final mark = b != null ? '${b[1]}- ' : '${n![1]}${int.parse(n[2]!) + 1}. ';
  final t = text.replaceRange(sel.start, sel.start, mark);
  c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: sel.start + mark.length));
  return true;
}

/// Puts [insert] at the cursor, on its own line(s).
void insertBlock(TextEditingController c, String insert) {
  final text = c.text;
  final at = c.selection.isValid ? c.selection.end : text.length;
  final lead = at > 0 && text[at - 1] != '\n' ? '\n' : '';
  final tail = at < text.length && text[at] != '\n' ? '\n' : '';
  final block = '$lead$insert$tail';
  c.value = TextEditingValue(text: text.replaceRange(at, at, block), selection: TextSelection.collapsed(offset: at + block.length));
}
