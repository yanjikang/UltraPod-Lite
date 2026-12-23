import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../core/models/audio_models.dart';
import 'local_library_store.dart';

LocalLibraryStore createLocalLibraryStore({String? overrideDbPath}) =>
    SqliteLocalLibraryStore(overrideDbPath: overrideDbPath);

class SqliteLocalLibraryStore implements LocalLibraryStore {
  final String? overrideDbPath;
  Database? _db;
  Future<void>? _closingFuture;
  static bool _ffiInitialized = false;

  SqliteLocalLibraryStore({this.overrideDbPath});

  DatabaseFactory _resolveFactory() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      if (!_ffiInitialized) {
        sqfliteFfiInit();
        _ffiInitialized = true;
      }
      return databaseFactoryFfi;
    }
    return sqflite.databaseFactorySqflitePlugin;
  }

  Future<void> _ensurePhase2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_kv_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS offline_audio_cache (
        track_id TEXT PRIMARY KEY,
        source_type TEXT NOT NULL,
        local_path TEXT NOT NULL,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        cached_at INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_offline_cache_source ON offline_audio_cache(source_type)',
    );
  }

  Future<void> _ensurePhase3MotionColumns(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(local_tracks)');
    final names = cols.map((c) => c['name']?.toString() ?? '').toSet();
    if (!names.contains('motion_artwork_url')) {
      await db.execute(
        'ALTER TABLE local_tracks ADD COLUMN motion_artwork_url TEXT',
      );
    }
    if (!names.contains('motion_artwork_path')) {
      await db.execute(
        'ALTER TABLE local_tracks ADD COLUMN motion_artwork_path TEXT',
      );
    }
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final factory = _resolveFactory();
    String targetPath;
    if (overrideDbPath != null) {
      targetPath = overrideDbPath!;
    } else {
      try {
        final dir = await getApplicationSupportDirectory();
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        targetPath = p.join(dir.path, 'ultrapod_local_index.db');
      } catch (_) {
        targetPath = inMemoryDatabasePath;
      }
    }

    _db = await factory.openDatabase(
      targetPath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE local_tracks (
              id TEXT PRIMARY KEY,
              source_type TEXT NOT NULL,
              title TEXT NOT NULL,
              artist TEXT NOT NULL,
              album TEXT NOT NULL,
              album_id TEXT NOT NULL,
              track_number INTEGER NOT NULL DEFAULT 1,
              duration_ms INTEGER NOT NULL DEFAULT 0,
              uri TEXT,
              folder_path TEXT,
              artwork_bytes BLOB,
              artwork_path TEXT,
              motion_artwork_url TEXT,
              motion_artwork_path TEXT,
              cover_primary INTEGER NOT NULL,
              cover_secondary INTEGER NOT NULL,
              lyrics TEXT,
              format TEXT NOT NULL,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_local_tracks_album ON local_tracks(album_id)',
          );
          await db.execute(
            'CREATE INDEX idx_local_tracks_artist ON local_tracks(artist)',
          );
          await db.execute(
            'CREATE INDEX idx_local_tracks_folder ON local_tracks(folder_path)',
          );

          await db.execute('''
            CREATE TABLE voice_memos (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              file_path TEXT,
              format TEXT NOT NULL,
              duration_ms INTEGER NOT NULL,
              created_at_ms INTEGER NOT NULL,
              created_label TEXT NOT NULL,
              waveform_json TEXT NOT NULL
            )
          ''');
          await _ensurePhase2Tables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _ensurePhase2Tables(db);
          }
          if (oldVersion < 3) {
            await _ensurePhase3MotionColumns(db);
          }
        },
      ),
    );
    await _ensurePhase3MotionColumns(_db!);
  }

  Future<Database> _ensureDb() async {
    if (_db == null) {
      await init();
    }
    return _db!;
  }

  @override
  Future<List<TrackModel>> loadAllTracks() async {
    final db = await _ensureDb();
    final rows = await db.query(
      'local_tracks',
      orderBy: 'album ASC, track_number ASC, title ASC',
    );
    return rows.map(TrackModel.fromSqlMap).toList(growable: false);
  }

  @override
  Future<void> upsertTracks(List<TrackModel> tracks) async {
    if (tracks.isEmpty) return;
    final db = await _ensureDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final track in tracks) {
        final map = track.toSqlMap()..['updated_at'] = now;
        batch.insert(
          'local_tracks',
          map,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> updateTrackFavorite(String trackId, bool isFavorite) async {
    final db = await _ensureDb();
    await db.update(
      'local_tracks',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [trackId],
    );
  }

  @override
  Future<void> clearTracks() async {
    final db = await _ensureDb();
    await db.delete('local_tracks');
  }

  @override
  Future<List<VoiceMemoModel>> loadVoiceMemos() async {
    final db = await _ensureDb();
    final rows = await db.query(
      'voice_memos',
      orderBy: 'created_at_ms DESC',
    );
    return rows.map((row) {
      final peaksRaw = (row['waveform_json'] as String?) ?? '[]';
      List<double> peaks = const [];
      try {
        final decoded = jsonDecode(peaksRaw) as List<dynamic>;
        peaks = decoded.map((e) => (e as num).toDouble()).toList();
      } catch (_) {}
      return VoiceMemoModel(
        id: row['id'] as String,
        title: row['title'] as String,
        filePath: row['file_path'] as String?,
        format: (row['format'] as String?) ?? 'M4A',
        duration: Duration(
          milliseconds: (row['duration_ms'] as num?)?.toInt() ?? 0,
        ),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (row['created_at_ms'] as num?)?.toInt() ?? 0,
        ),
        createdLabel: (row['created_label'] as String?) ?? '',
        waveformPeaks: peaks,
      );
    }).toList(growable: false);
  }

  @override
  Future<void> upsertVoiceMemo(VoiceMemoModel memo) async {
    final db = await _ensureDb();
    await db.insert(
      'voice_memos',
      {
        'id': memo.id,
        'title': memo.title,
        'file_path': memo.filePath,
        'format': memo.format,
        'duration_ms': memo.duration.inMilliseconds,
        'created_at_ms': memo.createdAt.millisecondsSinceEpoch,
        'created_label': memo.createdLabel,
        'waveform_json': jsonEncode(memo.waveformPeaks),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteVoiceMemo(String memoId) async {
    final db = await _ensureDb();
    await db.delete('voice_memos', where: 'id = ?', whereArgs: [memoId]);
  }

  @override
  Future<String?> loadSetting(String key) async {
    final db = await _ensureDb();
    final rows = await db.query(
      'app_kv_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  @override
  Future<void> saveSetting(String key, String? value) async {
    final db = await _ensureDb();
    if (value == null) {
      await db.delete('app_kv_settings', where: 'key = ?', whereArgs: [key]);
      return;
    }
    await db.insert(
      'app_kv_settings',
      {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<OfflineTrackCacheEntry>> loadOfflineCacheEntries(
    AudioSourceType sourceType,
  ) async {
    final db = await _ensureDb();
    final rows = await db.query(
      'offline_audio_cache',
      where: 'source_type = ?',
      whereArgs: [sourceType.name],
      orderBy: 'cached_at DESC',
    );
    return rows.map((row) {
      return OfflineTrackCacheEntry(
        trackId: (row['track_id'] as String?) ?? '',
        sourceType: AudioSourceType.fromName(row['source_type'] as String?),
        localPath: (row['local_path'] as String?) ?? '',
        sizeBytes: (row['size_bytes'] as num?)?.toInt() ?? 0,
        cachedAtMs: (row['cached_at'] as num?)?.toInt() ?? 0,
      );
    }).toList(growable: false);
  }

  @override
  Future<void> upsertOfflineCacheEntry(OfflineTrackCacheEntry entry) async {
    final db = await _ensureDb();
    await db.insert(
      'offline_audio_cache',
      {
        'track_id': entry.trackId,
        'source_type': entry.sourceType.name,
        'local_path': entry.localPath,
        'size_bytes': entry.sizeBytes,
        'cached_at': entry.cachedAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteOfflineCacheEntries(AudioSourceType sourceType) async {
    final db = await _ensureDb();
    await db.delete(
      'offline_audio_cache',
      where: 'source_type = ?',
      whereArgs: [sourceType.name],
    );
  }

  @override
  Future<void> close() async {
    if (_closingFuture != null) {
      await _closingFuture;
      return;
    }
    final active = _db;
    _db = null;
    if (active != null) {
      _closingFuture = active.close();
      try {
        await _closingFuture;
      } finally {
        _closingFuture = null;
      }
    }
  }
}
