import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../core/models/audio_models.dart';
import 'local_library_store.dart';

LocalLibraryStore createLocalLibraryStore({String? overrideDbPath}) =>
    SqliteLocalLibraryStore(overrideDbPath: overrideDbPath);

class SqliteLocalLibraryStore implements LocalLibraryStore {
  final String? overrideDbPath;
  Database? _db;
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
    return databaseFactory;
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
        version: 1,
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
        },
      ),
    );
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
  Future<void> close() async {
    final active = _db;
    _db = null;
    await active?.close();
  }
}
