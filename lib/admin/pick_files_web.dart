import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The browser's own file chooser (web admin only, so the phone app needs no extra plugin).
/// Returns (name, bytes) for each file, or null when nothing was chosen.
Future<List<(String, List<int>)>?> pickSongFiles() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..accept = '.docx,.doc,.pdf,.txt,.json';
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
