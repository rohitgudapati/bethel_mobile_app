import 'package:file_picker/file_picker.dart';

/// The files a church family list can come in (Church admin › Church family list › Upload file).
const familyFileTypes = ['docx', 'doc', 'pdf', 'txt', 'csv', 'json', 'xml', 'xlsx', 'xls'];

/// Lets the admin choose one file: on the phone from Files, iCloud Drive, Google Drive, Mail
/// attachments or Downloads; on the web admin from the computer. Returns (name, bytes), or
/// null when nothing was chosen.
Future<(String, List<int>)?> pickDataFile() async {
  final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: familyFileTypes, withData: true);
  final f = r?.files.firstOrNull;
  final bytes = f?.bytes;
  if (f == null || bytes == null) return null;
  return (f.name, bytes);
}
