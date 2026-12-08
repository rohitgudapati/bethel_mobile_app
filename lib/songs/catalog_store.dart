import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'catalog.dart';
import '../app/log.dart';

/// Keeps the last Songs catalog on the phone, so the Songs tab opens instantly and works
/// offline; the fresh one from the server replaces it quietly a moment later.
///
/// Songs are church content (the same for everyone), so this isn't kept per account.
/// One file of a few MB, in the app's cache folder; on the web nothing is kept.
abstract class SongCatalogStore {
  Future<SongCatalog?> read();
  Future<void> write(SongCatalog catalog);

  /// The phone's real store (a no-op store on the web).
  static SongCatalogStore device() => kIsWeb ? MemorySongCatalogStore() : _FileStore();
}

class _FileStore implements SongCatalogStore {
  static const _key = 'songs-snapshot';

  // Its own cache, so the image cache's clean-ups never throw the songs away.
  static final _cache = CacheManager(Config(_key, stalePeriod: const Duration(days: 365), maxNrOfCacheObjects: 4));

  @override
  Future<SongCatalog?> read() async {
    try {
      final hit = await _cache.getFileFromCache(_key);
      if (hit == null) return null;
      final body = await hit.file.readAsString();
      // A big catalog is a big file: read it in the background so the screen never stutters.
      return SongCatalog.fromJson(await compute(jsonDecode, body));
    } catch (err, st) {
      logQuietly('catalog_store:36', err, st);
      return null; // damaged or missing: load from the server as before
    }
  }

  @override
  Future<void> write(SongCatalog catalog) async {
    try {
      final body = await compute(_encode, catalog.toJson());
      await _cache.putFile(_key, body, key: _key, fileExtension: 'json', maxAge: const Duration(days: 365));
    } catch (err, st) {
      logQuietly('catalog_store:46', err, st);
      // Not saved: next start loads from the server, as before.
    }
  }

  static Uint8List _encode(Map<String, Object?> j) => Uint8List.fromList(utf8.encode(jsonEncode(j)));
}

/// Keeps the catalog in memory only (the web, and tests).
class MemorySongCatalogStore implements SongCatalogStore {
  MemorySongCatalogStore([this.saved]);
  SongCatalog? saved;
  int writes = 0;

  @override
  Future<SongCatalog?> read() async => saved;

  @override
  Future<void> write(SongCatalog catalog) async {
    writes++;
    saved = catalog;
  }
}
