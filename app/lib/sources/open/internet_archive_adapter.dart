import 'dart:convert';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';

/// Internet Archive 公开音频档案适配器（免 API Key 对接官方 advancedsearch 与 metadata 接口）
class InternetArchiveSourceAdapter extends AudioSourceAdapter {
  http.Client? _httpClient;
  final Duration timeout;
  final int maxItemsPerSearch;

  bool _isSyncing = false;
  String _activeQuery = '';
  String? _lastStatusMessage;
  final List<AlbumModel> _remoteAlbums = [];

  InternetArchiveSourceAdapter({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
    this.maxItemsPerSearch = 6,
  }) {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  @override
  AudioSourceType get sourceType => AudioSourceType.internetArchive;

  @override
  SourceCapabilities getCapabilities() {
    return const SourceCapabilities(
      canSearch: true,
      supportsLyrics: false,
      supportsOfflineCache: true,
      supportsPlaybackSpeed: true,
      supportsDirectControl: true,
      supportsQueueEdit: true,
    );
  }

  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _remoteAlbums.isNotEmpty;
  String get activeQuery => _activeQuery;
  String? get lastStatusMessage => _lastStatusMessage;

  /// 检索并解析 Internet Archive 公开音频档案及直连音频流
  Future<String> searchAndSync({String query = ''}) async {
    if (_isSyncing) return '正在检索公开音频档案...';
    _isSyncing = true;
    try {
      final cleanQuery = query.trim();
      _activeQuery = cleanQuery;
      final qExpr = cleanQuery.isEmpty
          ? 'mediatype:(audio) AND (subject:jazz OR subject:classical OR subject:ambient)'
          : 'mediatype:(audio) AND ($cleanQuery)';

      final searchUri = Uri.https(
        'archive.org',
        '/advancedsearch.php',
        <String, dynamic>{
          'q': qExpr,
          'fl[]': ['identifier', 'title', 'creator', 'year'],
          'sort[]': 'downloads desc',
          'rows': '$maxItemsPerSearch',
          'page': '1',
          'output': 'json',
        },
      );

      final searchResp = await _client.get(searchUri).timeout(timeout);
      if (searchResp.statusCode < 200 || searchResp.statusCode >= 300) {
        throw Exception('HTTP ${searchResp.statusCode}');
      }

      final root = jsonDecode(
        utf8.decode(searchResp.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final respNode = root['response'];
      if (respNode is! Map<String, dynamic>) {
        throw const FormatException('Internet Archive 搜索响应结构异常');
      }

      final docs = (respNode['docs'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList(growable: false) ??
          const [];

      final fetchedAlbums = <AlbumModel>[];
      for (final doc in docs) {
        final identifier = (doc['identifier'] as String?)?.trim() ?? '';
        if (identifier.isEmpty) continue;
        try {
          final album = await _fetchItemMetadata(identifier, summaryDoc: doc);
          if (album != null && album.tracks.isNotEmpty) {
            fetchedAlbums.add(album);
          }
        } catch (_) {}
      }

      if (fetchedAlbums.isEmpty) {
        _lastStatusMessage = cleanQuery.isEmpty
            ? '未获取到可直连播放的音频档案'
            : '未找到匹配 "$cleanQuery" 的公开音频档案';
        return _lastStatusMessage!;
      }

      _remoteAlbums
        ..clear()
        ..addAll(fetchedAlbums);
      final trackTotal =
          fetchedAlbums.fold<int>(0, (sum, a) => sum + a.tracks.length);
      _lastStatusMessage =
          'Internet Archive 已加载 ${fetchedAlbums.length} 个档案 ($trackTotal 首)';
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'Archive 检索失败: $e';
      return _lastStatusMessage!;
    } finally {
      _isSyncing = false;
    }
  }

  Future<AlbumModel?> _fetchItemMetadata(
    String identifier, {
    required Map<String, dynamic> summaryDoc,
  }) async {
    final metaUri = Uri.https('archive.org', '/metadata/$identifier');
    final resp = await _client.get(metaUri).timeout(timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) return null;

    final body = jsonDecode(
      utf8.decode(resp.bodyBytes, allowMalformed: true),
    ) as Map<String, dynamic>;
    final meta = (body['metadata'] as Map<String, dynamic>?) ?? summaryDoc;
    final rawFiles = (body['files'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList(growable: false) ??
        const [];

    final albumTitle = _stringField(meta['title']) ??
        _stringField(summaryDoc['title']) ??
        identifier;
    final artist = _stringField(meta['creator']) ??
        _stringField(summaryDoc['creator']) ??
        'Internet Archive';
    final year = _stringField(meta['year']) ??
        _stringField(summaryDoc['year']) ??
        '公开档案';
    final coverUrl = 'https://archive.org/services/img/$identifier';

    final tracks = parseAudioFilesFromMetadata(
      identifier: identifier,
      albumTitle: albumTitle,
      defaultArtist: artist,
      coverUrl: coverUrl,
      files: rawFiles,
    );
    if (tracks.isEmpty) return null;

    return AlbumModel(
      id: 'ia:$identifier',
      sourceType: sourceType,
      title: albumTitle,
      artist: artist,
      year: year,
      artworkPath: coverUrl,
      coverPrimary: const Color(0xFF78350F),
      coverSecondary: const Color(0xFFFBBF24),
      tracks: tracks,
    );
  }

  /// 从 Archive.org `files` 节点筛选并解析可流式播放的公开音频文件（对同名衍生格式自动去重）
  static List<TrackModel> parseAudioFilesFromMetadata({
    required String identifier,
    required String albumTitle,
    required String defaultArtist,
    required String coverUrl,
    required List<Map<String, dynamic>> files,
  }) {
    final chosenByStem = <String, (int priority, Map<String, dynamic> file)>{};

    for (final file in files) {
      final name = (file['name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      final lower = name.toLowerCase();
      int? priority;
      if (lower.endsWith('.mp3')) {
        priority = 3; // 跨平台流式缓冲兼容性最佳
      } else if (lower.endsWith('.flac')) {
        priority = 2;
      } else if (lower.endsWith('.ogg') || lower.endsWith('.m4a')) {
        priority = 1;
      }
      if (priority == null) continue;

      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot).toLowerCase() : lower;
      final existing = chosenByStem[stem];
      if (existing == null || priority > existing.$1) {
        chosenByStem[stem] = (priority, file);
      }
    }

    final tracks = <TrackModel>[];
    var index = 1;
    for (final entry in chosenByStem.values) {
      final f = entry.$2;
      final fileName = (f['name'] as String).trim();
      final dot = fileName.lastIndexOf('.');
      final baseName = dot > 0 ? fileName.substring(0, dot) : fileName;
      final ext =
          dot > 0 ? fileName.substring(dot + 1).toUpperCase() : 'MP3';
      final title = _stringField(f['title']) ?? baseName;
      final artist = _stringField(f['creator']) ??
          _stringField(f['artist']) ??
          defaultArtist;
      final trackNo = _parseTrackNumber(f['track'], fallback: index);
      final duration = _parseArchiveDuration(f['length']);

      final encodedSegments = fileName
          .split('/')
          .map(Uri.encodeComponent)
          .join('/');
      final streamUrl =
          'https://archive.org/download/${Uri.encodeComponent(identifier)}/$encodedSegments';

      tracks.add(
        TrackModel(
          id: 'ia:$identifier:$fileName',
          sourceType: AudioSourceType.internetArchive,
          title: title,
          artist: artist,
          album: albumTitle,
          albumId: 'ia:$identifier',
          trackNumber: trackNo,
          duration: duration,
          uri: streamUrl,
          artworkPath: coverUrl,
          coverPrimary: const Color(0xFF78350F),
          coverSecondary: const Color(0xFFFBBF24),
          format: ext,
        ),
      );
      index++;
    }

    tracks.sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
    return tracks;
  }

  static String? _stringField(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    if (raw is List && raw.isNotEmpty) {
      final first = raw.first?.toString().trim();
      if (first != null && first.isNotEmpty) return first;
    }
    if (raw is num) return '$raw';
    return null;
  }

  static int _parseTrackNumber(Object? raw, {required int fallback}) {
    if (raw == null) return fallback;
    final str = raw.toString().split('/').first.trim();
    return int.tryParse(str) ?? fallback;
  }

  static Duration _parseArchiveDuration(Object? raw) {
    if (raw == null) return const Duration(seconds: 210);
    final text = raw.toString().trim();
    if (text.contains(':')) {
      final parts = text.split(':').map((e) => int.tryParse(e) ?? 0).toList();
      if (parts.length == 2) {
        return Duration(minutes: parts[0], seconds: parts[1]);
      }
      if (parts.length == 3) {
        return Duration(
          hours: parts[0],
          minutes: parts[1],
          seconds: parts[2],
        );
      }
    }
    final sec = double.tryParse(text);
    if (sec != null && sec > 0) {
      return Duration(milliseconds: (sec * 1000).round());
    }
    return const Duration(seconds: 210);
  }

  List<AlbumModel> _activeAlbums() =>
      _remoteAlbums.isNotEmpty ? List.unmodifiable(_remoteAlbums) : _demoAlbums;

  @override
  Future<List<AlbumModel>> fetchAlbums() async => _activeAlbums();

  @override
  Future<List<TrackModel>> fetchTracks() async =>
      _activeAlbums().expand((a) => a.tracks).toList(growable: false);

  @override
  Future<List<ArtistModel>> fetchArtists() async =>
      groupAlbumsIntoArtists(sourceType, _activeAlbums());

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async {
    final tracks = await fetchTracks();
    return [
      PlaylistModel(
        id: 'internetArchive-featured',
        sourceType: sourceType,
        name: _remoteAlbums.isNotEmpty
            ? 'Archive 检索结果 (${_activeQuery.isEmpty ? "精选" : _activeQuery})'
            : 'Internet Archive 精选歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }

  static final List<AlbumModel> _demoAlbums = groupTracksIntoAlbums(
    AudioSourceType.internetArchive,
    const [
      TrackModel(
        id: 'oa1-t1',
        sourceType: AudioSourceType.internetArchive,
        title: '78rpm Vinyl Transfer',
        artist: 'Internet Archive',
        album: 'Public Domain Tapes',
        albumId: 'oa1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        coverPrimary: Color(0xFF78350F),
        coverSecondary: Color(0xFFFBBF24),
      ),
      TrackModel(
        id: 'oa1-t2',
        sourceType: AudioSourceType.internetArchive,
        title: 'CC-BY Ambient',
        artist: 'Internet Archive',
        album: 'Public Domain Tapes',
        albumId: 'oa1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        coverPrimary: Color(0xFF78350F),
        coverSecondary: Color(0xFFFBBF24),
      ),
      TrackModel(
        id: 'oa1-t3',
        sourceType: AudioSourceType.internetArchive,
        title: 'Radio Static',
        artist: 'Internet Archive',
        album: 'Public Domain Tapes',
        albumId: 'oa1',
        trackNumber: 3,
        duration: Duration(seconds: 233),
        coverPrimary: Color(0xFF78350F),
        coverSecondary: Color(0xFFFBBF24),
      ),
    ],
  );
}
