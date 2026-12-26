/// Picking files is for the web admin only; in the app this does nothing.
Future<List<(String, List<int>)>?> pickSongFiles() async => null;

/// One church family list file (web admin only).
Future<(String, List<int>)?> pickFamilyFile() async => null;

/// Saving a file is for the web admin only; false here (the caller shows the text instead).
Future<bool> downloadTextFile(String name, String text) async => false;
