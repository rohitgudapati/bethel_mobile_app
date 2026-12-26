import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The browser's own file chooser (web admin only, so the phone app needs no extra plugin).
/// Returns (name, bytes) for each file, or null when nothing was chosen.
Future<List<(String, List<int>)>?> pickSongFiles() => _pickFiles('.docx,.doc,.pdf,.txt,.json,.xml', multiple: true);

/// One church family list file (Church family list › Upload file).
Future<(String, List<int>)?> pickFamilyFile() async =>
    (await _pickFiles('.docx,.doc,.pdf,.txt,.csv,.json,.xml,.xlsx,.xls', multiple: false))?.firstOrNull;

Future<List<(String, List<int>)>?> _pickFiles(String accept, {required bool multiple}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = multiple
    ..accept = accept;
  final chosen = Completer<web.FileList?>();
  input.onchange = ((web.Event _) {
    if (!chosen.isCompleted) chosen.complete(input.files);
  }).toJS;
  input.oncancel = ((web.Event _) {
    if (!chosen.isCompleted) chosen.complete(null);
  }).toJS;
  input.click();
  final files = await chosen.future;
  if (files == null || files.length == 0) return null;
  final out = <(String, List<int>)>[];
  for (var i = 0; i < files.length; i++) {
    final f = files.item(i);
    if (f == null) continue;
    final buffer = await f.arrayBuffer().toDart;
    out.add((f.name, buffer.toDart.asUint8List()));
  }
  return out;
}

/// Saves [text] as a file named [name] in the browser's downloads.
Future<bool> downloadTextFile(String name, String text) async {
  final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: 'text/plain;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  a.click();
  web.URL.revokeObjectURL(url);
  return true;
}
