import 'dart:convert';

/// Reading a church family file (wireframe Z9, with families): CSV or text (one person per
/// line, a header row naming the columns), JSON, XML, or Word/PDF lines read by the server.
///
/// Columns: Name, Birthday (day and month; the year is optional, and only a child's age is ever
/// shown), Phone, Email, Child (yes/no), Parent 1, Parent 2, Spouse, Anniversary. Parent and
/// Spouse name another person in the file or on the list: by phone, email or name.

class BirthdayRow {
  BirthdayRow({
    required this.line,
    required this.name,
    this.month,
    this.day,
    this.year,
    this.phone = '',
    this.email = '',
    this.parent = '',
    this.parent2 = '',
    this.child = false,
    this.spouse = '',
    this.anniversary,
    this.anniversaryRaw = '',
    this.raw = '',
  });
  final int line;
  final String name;
  final int? month;
  final int? day;
  final int? year;
  final String phone;
  final String email;
  final String parent;
  final String parent2;
  final bool child;
  final String spouse;
  final ({int month, int day, int? year})? anniversary;
  final String anniversaryRaw;

  /// The birthday as written, for the report (empty: no birthday, fine for a parent or spouse).
  final String raw;

  Map<String, Object?> toJson() => {
        'line': line,
        'name': name,
        'month': month,
        'day': day,
        if (year != null) 'year': year,
        'raw': raw,
        'phone': phone,
        'email': email,
        if (child) 'child': true,
        if (parent.isNotEmpty) 'parent': parent,
        if (parent2.isNotEmpty) 'parent2': parent2,
        if (spouse.isNotEmpty) 'spouse': spouse,
        if (anniversary != null) ...{
          'anniversaryMonth': anniversary!.month,
          'anniversaryDay': anniversary!.day,
          if (anniversary!.year != null) 'anniversaryYear': anniversary!.year,
        },
        if (anniversaryRaw.isNotEmpty) 'anniversaryRaw': anniversaryRaw,
      };
}

const _monthNames = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// Reads a date as written: "Dec 25", "25 December 1990", "12/25", "25/12/1990" (with
/// [monthFirst] false), "1990-12-25". The date isn't checked here (the server does): "Feb 31"
/// comes back as 2/31 so the report can say why.
({int month, int day, int? year})? parseBirthday(String text, {bool monthFirst = true}) {
  final s = text.trim().toLowerCase().replaceAll(RegExp(r'(\d)(st|nd|rd|th)\b'), r'$1');
  if (s.isEmpty) return null;
  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(s);
  if (m != null) return (month: int.parse(m[2]!), day: int.parse(m[3]!), year: int.parse(m[1]!));
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})(?:[-/.](\d{2,4}))?$').firstMatch(s);
  if (m != null) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    var y = int.tryParse(m[3] ?? '');
    if (y != null && y < 100) y += y > 30 ? 1900 : 2000;
    // A number over 12 can only be the day.
    final mf = a > 12 ? false : (b > 12 ? true : monthFirst);
    return mf ? (month: a, day: b, year: y) : (month: b, day: a, year: y);
  }
  int? monthOf(String w) {
    final i = _monthNames.indexWhere((n) => w.startsWith(n));
    return i < 0 ? null : i + 1;
  }

  m = RegExp(r'^([a-z]+)\.?\s+(\d{1,2}),?(?:\s+(\d{4}))?$').firstMatch(s);
  if (m != null && monthOf(m[1]!) != null) return (month: monthOf(m[1]!)!, day: int.parse(m[2]!), year: int.tryParse(m[3] ?? ''));
  m = RegExp(r'^(\d{1,2})\s+([a-z]+)\.?,?(?:\s+(\d{4}))?$').firstMatch(s);
  if (m != null && monthOf(m[2]!) != null) return (month: monthOf(m[2]!)!, day: int.parse(m[1]!), year: int.tryParse(m[3] ?? ''));
  return null;
}

/// "yes", "y", "true", "1", "child", "x" count as yes.
bool _yes(String s) => const ['yes', 'y', 'true', '1', 'child', 'x', '✓'].contains(s.trim().toLowerCase());

List<String> _cells(String line) {
  final sep = line.contains('\t') ? '\t' : (line.contains(';') && !line.contains(',') ? ';' : ',');
  final out = <String>[];
  final b = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (quoted && i + 1 < line.length && line[i + 1] == '"') {
        b.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (c == sep && !quoted) {
      out.add(b.toString().trim());
      b.clear();
    } else {
      b.write(c);
    }
  }
  out.add(b.toString().trim());
  return out;
}

/// The first header that holds any of [names] and none of [not].
int _col(List<String> header, List<String> names, {List<String> not = const [], int skip = -1}) {
  for (var i = 0; i < header.length; i++) {
    if (i == skip) continue;
    final h = header[i].toLowerCase();
    if (names.any(h.contains) && !not.any(h.contains)) return i;
  }
  return -1;
}

/// Where each column is, from a header row (or -1).
({int name, int date, int phone, int email, int child, int parent, int parent2, int spouse, int anniversary}) _columns(List<String> header) {
  const wedding = ['anniv', 'wedding', 'married', 'marriage'];
  final name = _col(header, ['name'], not: ['parent', 'spouse', 'husband', 'wife', 'father', 'mother', 'guardian']);
  var date = _col(header, ['birth', 'dob'], not: wedding);
  if (date < 0) date = _col(header, ['date', 'day'], not: wedding);
  final parent = _col(header, ['parent 1', 'parent1', 'father', 'parent', 'guardian']);
  var parent2 = _col(header, ['parent 2', 'parent2', 'mother'], skip: parent);
  if (parent2 < 0) parent2 = _col(header, ['parent', 'guardian'], skip: parent);
  return (
    name: name,
    date: date,
    phone: _col(header, ['phone', 'mobile', 'cell']),
    email: _col(header, ['mail']),
    child: _col(header, ['child', 'kid'], not: ['parent']),
    parent: parent,
    parent2: parent2,
    spouse: _col(header, ['spouse', 'husband', 'wife', 'partner']),
    anniversary: _col(header, wedding),
  );
}

/// Rows of a CSV or text file. Without a header row, the columns are Name, Birthday, Phone,
/// Email, Parent. Returns the rows and the columns found.
({List<BirthdayRow> rows, List<String> columns}) birthdaysFromLines(List<(int, String)> lines, {bool monthFirst = true}) {
  final rows = <BirthdayRow>[];
  if (lines.isEmpty) return (rows: rows, columns: const []);
  var header = _cells(lines.first.$2);
  var start = 1;
  var c = _columns(header);
  if (c.name < 0 || (c.date < 0 && c.spouse < 0 && c.parent < 0)) {
    header = ['Name', 'Birthday', 'Phone', 'Email', 'Parent'];
    c = _columns(header);
    start = 0;
  }
  String at(List<String> cells, int i) => i >= 0 && i < cells.length ? cells[i] : '';
  for (final (line, text) in lines.skip(start)) {
    final cells = _cells(text);
    if (cells.every((x) => x.isEmpty)) continue;
    final raw = at(cells, c.date);
    final d = parseBirthday(raw, monthFirst: monthFirst);
    final annRaw = at(cells, c.anniversary);
    rows.add(BirthdayRow(
      line: line,
      name: at(cells, c.name),
      month: d?.month,
      day: d?.day,
      year: d?.year,
      phone: at(cells, c.phone),
      email: at(cells, c.email),
      child: _yes(at(cells, c.child)),
      parent: at(cells, c.parent),
      parent2: at(cells, c.parent2),
      spouse: at(cells, c.spouse),
      anniversary: parseBirthday(annRaw, monthFirst: monthFirst),
      anniversaryRaw: annRaw,
      raw: raw,
    ));
  }
  final found = [
    for (final i in [c.name, c.date, c.phone, c.email, c.child, c.parent, c.parent2, c.spouse, c.anniversary])
      if (i >= 0 && i < header.length) header[i],
  ];
  return (rows: rows, columns: found);
}

BirthdayRow _fromMap(Map m, int line, bool monthFirst) {
  String s(List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
    }
    return '';
  }

  final raw = s(['birthday', 'date', 'dob']);
  final d = m['month'] != null && m['day'] != null
      ? (month: int.tryParse('${m['month']}') ?? 0, day: int.tryParse('${m['day']}') ?? 0, year: int.tryParse('${m['year'] ?? ''}'))
      : parseBirthday(raw, monthFirst: monthFirst);
  final annRaw = s(['anniversary', 'wedding', 'weddingDate']);
  return BirthdayRow(
    line: line,
    name: s(['name']),
    month: d?.month,
    day: d?.day,
    year: d?.year,
    phone: s(['phone']),
    email: s(['email']),
    child: m['child'] == true || _yes(s(['child'])),
    parent: s(['parent', 'parent1', 'father']),
    parent2: s(['parent2', 'mother']),
    spouse: s(['spouse', 'husband', 'wife']),
    anniversary: parseBirthday(annRaw, monthFirst: monthFirst),
    anniversaryRaw: annRaw,
    raw: raw.isEmpty && d != null ? '${d.month}/${d.day}' : raw,
  );
}

/// JSON: a list of {name, birthday (or month and day), phone, email, child, parent, parent2,
/// spouse, anniversary}.
List<BirthdayRow> birthdaysFromJson(String text, {bool monthFirst = true}) {
  final data = jsonDecode(text);
  final list = data is List ? data : (data is Map ? data.values.firstWhere((v) => v is List, orElse: () => const []) as List : const []);
  return [
    for (final (i, m) in list.indexed)
      if (m is Map) _fromMap(m, i + 1, monthFirst),
  ];
}

/// XML: <person name="…" birthday="…" phone="…" email="…" child="yes" parent="…" parent2="…"
/// spouse="…" anniversary="…"/> (or child elements with those names).
List<BirthdayRow> birthdaysFromXml(String text, {bool monthFirst = true}) {
  String? attr(String tag, String n) {
    final m = RegExp('\\b$n\\s*=\\s*("([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(tag);
    return m == null ? null : (m.group(2) ?? m.group(3));
  }

  String? element(String body, String n) {
    final m = RegExp('<$n\\b[^>]*>([\\s\\S]*?)</$n>', caseSensitive: false).firstMatch(body);
    return m?.group(1)?.trim();
  }

  final out = <BirthdayRow>[];
  for (final m in RegExp(r'<(person|member|row)\b([^>]*?)(?:/>|>([\s\S]*?)</\1>)', caseSensitive: false).allMatches(text)) {
    final head = m.group(2) ?? '', body = m.group(3) ?? '';
    final map = {
      for (final k in ['name', 'birthday', 'date', 'phone', 'email', 'child', 'parent', 'parent2', 'spouse', 'anniversary'])
        k: attr(head, k) ?? element(body, k) ?? '',
    };
    out.add(_fromMap(map, '\n'.allMatches(text.substring(0, m.start)).length + 1, monthFirst));
  }
  return out;
}

/// The template admins download (Church family list › Template). One family as the example:
/// Vinod and Madhavi, married Jan 2, 2001; Jessie (10, no phone), Sharon and Nathan.
const birthdayTemplateText = '''Name,Birthday,Phone,Email,Child,Parent 1,Parent 2,Spouse,Anniversary
Vinod Kumar,Mar 2,+1 630 555 0110,vinod@example.com,,,,Madhavi Kumar,Jan 2 2001
Madhavi Kumar,Apr 9,+1 630 555 0111,,,,,Vinod Kumar,Jan 2 2001
Jessie Kumar,Dec 30 2016,,,yes,Vinod Kumar,Madhavi Kumar,,
Sharon Kumar,Jan 5 2012,+1 630 555 0112,,yes,Vinod Kumar,Madhavi Kumar,,
Nathan Kumar,Jan 20 2000,+1 630 555 0113,,,Vinod Kumar,Madhavi Kumar,,
''';
