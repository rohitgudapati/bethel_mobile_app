import 'dart:convert';

/// Reading a church birthday file (wireframe Z9): CSV or text (one person per line, a header
/// row naming the columns), JSON, XML, or Word/PDF lines read by the server. Columns: Name,
/// Birthday (day and month; the year is optional and never shown), Phone, Email, Parent.

class BirthdayRow {
  BirthdayRow({required this.line, required this.name, this.month, this.day, this.year, this.phone = '', this.email = '', this.parent = '', this.raw = ''});
  final int line;
  final String name;
  final int? month;
  final int? day;
  final int? year;
  final String phone;
  final String email;
  final String parent;

  /// The birthday as written, for the report.
  final String raw;

  Map<String, Object?> toJson() => {
        'line': line,
        'name': name,
        'month': month,
        'day': day,
        if (year != null) 'year': year,
        'phone': phone,
        'email': email,
        if (parent.isNotEmpty) 'parent': parent,
      };
}

const _monthNames = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// Reads a birthday as written: "Dec 25", "25 December 1990", "12/25", "25/12/1990" (with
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

int _col(List<String> header, List<String> names) => header.indexWhere((h) => names.any((n) => h.toLowerCase().contains(n)));

/// Rows of a CSV or text file. Without a header row, the columns are Name, Birthday, Phone, Email.
/// Returns the rows and the columns found.
({List<BirthdayRow> rows, List<String> columns}) birthdaysFromLines(List<(int, String)> lines, {bool monthFirst = true}) {
  final rows = <BirthdayRow>[];
  if (lines.isEmpty) return (rows: rows, columns: const []);
  var header = _cells(lines.first.$2);
  var start = 1;
  var name = _col(header, ['name']), date = _col(header, ['birth', 'date', 'dob', 'day']);
  if (name < 0 || date < 0) {
    header = ['Name', 'Birthday', 'Phone', 'Email', 'Parent'];
    name = 0;
    date = 1;
    start = 0;
  }
  final phone = _col(header, ['phone', 'mobile', 'cell']), email = _col(header, ['mail']), parent = _col(header, ['parent', 'guardian']);
  String at(List<String> c, int i) => i >= 0 && i < c.length ? c[i] : '';
  for (final (line, text) in lines.skip(start)) {
    final c = _cells(text);
    if (c.every((x) => x.isEmpty)) continue;
    final raw = at(c, date);
    final d = parseBirthday(raw, monthFirst: monthFirst);
    rows.add(BirthdayRow(
      line: line,
      name: at(c, name),
      month: d?.month,
      day: d?.day,
      year: d?.year,
      phone: at(c, phone),
      email: at(c, email),
      parent: at(c, parent),
      raw: raw,
    ));
  }
  final found = [for (final i in [name, date, phone, email, parent]) if (i >= 0 && i < header.length) header[i]];
  return (rows: rows, columns: found);
}

/// JSON: a list of {name, birthday (or month and day), phone, email, parent}.
List<BirthdayRow> birthdaysFromJson(String text, {bool monthFirst = true}) {
  final data = jsonDecode(text);
  final list = data is List ? data : (data is Map ? data.values.firstWhere((v) => v is List, orElse: () => const []) as List : const []);
  return [
    for (final (i, m) in list.indexed)
      if (m is Map)
        () {
          final raw = '${m['birthday'] ?? m['date'] ?? m['dob'] ?? ''}';
          final d = m['month'] != null && m['day'] != null
              ? (month: int.tryParse('${m['month']}') ?? 0, day: int.tryParse('${m['day']}') ?? 0, year: int.tryParse('${m['year'] ?? ''}'))
              : parseBirthday(raw, monthFirst: monthFirst);
          return BirthdayRow(
            line: i + 1,
            name: '${m['name'] ?? ''}'.trim(),
            month: d?.month,
            day: d?.day,
            year: d?.year,
            phone: '${m['phone'] ?? ''}',
            email: '${m['email'] ?? ''}',
            parent: '${m['parent'] ?? ''}',
            raw: raw.isEmpty && d != null ? '${d.month}/${d.day}' : raw,
          );
        }(),
  ];
}

/// XML: <person name="…" birthday="…" phone="…" email="…"/> (or child elements with those names).
List<BirthdayRow> birthdaysFromXml(String text, {bool monthFirst = true}) {
  String? attr(String tag, String n) {
    final m = RegExp('$n\\s*=\\s*("([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(tag);
    return m == null ? null : (m.group(2) ?? m.group(3));
  }

  String? child(String body, String n) {
    final m = RegExp('<$n\\b[^>]*>([\\s\\S]*?)</$n>', caseSensitive: false).firstMatch(body);
    return m?.group(1)?.trim();
  }

  final out = <BirthdayRow>[];
  for (final m in RegExp(r'<(person|member|row)\b([^>]*?)(?:/>|>([\s\S]*?)</\1>)', caseSensitive: false).allMatches(text)) {
    final head = m.group(2) ?? '', body = m.group(3) ?? '';
    String get(String n) => attr(head, n) ?? child(body, n) ?? '';
    final raw = get('birthday').isNotEmpty ? get('birthday') : get('date');
    final d = parseBirthday(raw, monthFirst: monthFirst);
    out.add(BirthdayRow(
      line: '\n'.allMatches(text.substring(0, m.start)).length + 1,
      name: get('name'),
      month: d?.month,
      day: d?.day,
      year: d?.year,
      phone: get('phone'),
      email: get('email'),
      parent: get('parent'),
      raw: raw,
    ));
  }
  return out;
}

const birthdayTemplateText = '''Name,Birthday,Phone,Email,Parent
Samuel Raju,Dec 25,+1 630 555 0101,samuel@example.com,
Joel Kumari,Dec 27,,,grace@example.com
''';
