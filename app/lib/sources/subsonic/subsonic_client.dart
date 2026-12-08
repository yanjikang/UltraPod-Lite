import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import '../../core/models/audio_models.dart';
import 'subsonic_auth.dart';

/// Subsonic / OpenSubsonic 连通性探测结果
class SubsonicPingResult {
  final bool ok;
  final String serverType;
  final String serverVersion;
  final bool isOpenSubsonic;
  final bool supportsStructuredLyrics;
  final String message;

  const SubsonicPingResult({
    required this.ok,
    this.serverType = 'Subsonic',
    this.serverVersion = '',
    this.isOpenSubsonic = false,
    this.supportsStructuredLyrics = false,
    required this.message,
  });
}

/// Subsonic 分页检索与曲库拉取切片结果
class SubsonicCatalogSlice {
  final List<AlbumModel> albums;
  final List<TrackModel> songs;
  final List<ArtistModel> artists;

  const SubsonicCatalogSlice({
    this.albums = const [],
    this.songs = const [],
    this.artists = const [],
  });
}

/// 兼容 Navidrome / Gonic / OpenSubsonic 扩展的 REST API 客户端
class SubsonicClient {
  static const String idPrefix = 'sub:';

  http.Client? _http;
  final Duration timeout;

  SubsonicClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 12),
  }) : _http = httpClient;

  http.Client get _client => _http ??= http.Client();

  static String toNamespacedId(String rawId) =>
      rawId.startsWith(idPrefix) ? rawId : '$idPrefix$rawId';

  static String toRawId(String id) =>
      id.startsWith(idPrefix) ? id.substring(idPrefix.length) : id;

  /// 执行标准 Subsonic JSON GET 请求并提取 `subsonic-response` 节点
  Future<Map<String, dynamic>> requestJson(
    SubsonicConfig config,
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    final uri = config.buildEndpointUri(endpoint, params);
    final response = await _client.get(uri).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }
    final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
    final root = jsonDecode(bodyText) as Map<String, dynamic>;
    final subResp = root['subsonic-response'];
    if (subResp is! Map<String, dynamic>) {
      throw const FormatException('非法的 Subsonic JSON 响应格式');
    }
    final status = (subResp['status'] as String?) ?? 'failed';
    if (status != 'ok') {
      final err = subResp['error'];
      if (err is Map<String, dynamic>) {
        final code = err['code'];
        final msg = err['message'] ?? '认证或请求失败';
        throw Exception('Subsonic 错误 ($code): $msg');
      }
      throw Exception('Subsonic 服务器返回状态: $status');
    }
    return subResp;
  }

  /// 测试服务器连通性、鉴权状态及 OpenSubsonic 扩展支持（如 songLyrics）
  Future<SubsonicPingResult> ping(SubsonicConfig config) async {
    if (!config.isConfigured) {
      return const SubsonicPingResult(
        ok: false,
        message: '请先填写服务器 URL、用户名与密码',
      );
    }
    try {
      final resp = await requestJson(config, 'ping');
      final type = (resp['type'] as String?) ?? 'Subsonic';
      final serverVer =
          (resp['serverVersion'] as String?) ?? (resp['version'] as String?) ?? '';
      final isOpen = (resp['openSubsonic'] as bool?) ?? false;

      var hasSongLyrics = false;
      if (isOpen) {
        try {
          final extResp = await requestJson(config, 'getOpenSubsonicExtensions');
          final exts = extResp['openSubsonicExtensions'];
          if (exts is List) {
            for (final item in exts) {
              if (item is Map && item['name'] == 'songLyrics') {
                hasSongLyrics = true;
                break;
              }
            }
          }
        } catch (_) {}
      }

      final openTag = isOpen ? ' (OpenSubsonic)' : '';
      final verTag = serverVer.isNotEmpty ? ' $serverVer' : '';
      return SubsonicPingResult(
        ok: true,
        serverType: type,
        serverVersion: serverVer,
        isOpenSubsonic: isOpen,
        supportsStructuredLyrics: hasSongLyrics,
        message: '已连接 $type$verTag$openTag',
      );
    } catch (e) {
      return SubsonicPingResult(
        ok: false,
        message: '连接失败: ${_cleanError(e)}',
      );
    }
  }

  /// 分页拉取专辑列表 (`getAlbumList2.view`)
  Future<List<AlbumModel>> fetchAlbumListPage(
    SubsonicConfig config, {
    int size = 40,
    int offset = 0,
    String type = 'alphabeticalByName',
  }) async {
    final resp = await requestJson(config, 'getAlbumList2', {
      'type': type,
      'size': '$size',
      'offset': '$offset',
    });
    final listNode = resp['albumList2'];
    if (listNode is! Map<String, dynamic>) return const [];
    final rawAlbums = _asMapList(listNode['album']);
    return rawAlbums
        .map((a) => parseAlbumSummary(config, a, tracks: const []))
        .toList(growable: false);
  }

  /// 拉取单张专辑详情及曲目列表 (`getAlbum.view`)
  Future<AlbumModel?> fetchAlbumDetail(
    SubsonicConfig config,
    String albumId,
  ) async {
    final rawId = toRawId(albumId);
    final resp = await requestJson(config, 'getAlbum', {'id': rawId});
    final albumNode = resp['album'];
    if (albumNode is! Map<String, dynamic>) return null;
    final songs = _asMapList(albumNode['song'])
        .map((s) => parseSong(config, s))
        .toList(growable: false);
    return parseAlbumSummary(config, albumNode, tracks: songs);
  }

  /// 通过 `search3.view` 分页批量拉取曲目/专辑/艺术家或执行搜索过滤
  Future<SubsonicCatalogSlice> searchCatalog(
    SubsonicConfig config, {
    String query = '',
    int albumCount = 40,
    int albumOffset = 0,
    int songCount = 100,
    int songOffset = 0,
    int artistCount = 40,
    int artistOffset = 0,
  }) async {
    final resp = await requestJson(config, 'search3', {
      'query': query,
      'albumCount': '$albumCount',
      'albumOffset': '$albumOffset',
      'songCount': '$songCount',
      'songOffset': '$songOffset',
      'artistCount': '$artistCount',
      'artistOffset': '$artistOffset',
    });
    final resNode = resp['searchResult3'];
    if (resNode is! Map<String, dynamic>) {
      return const SubsonicCatalogSlice();
    }

    final songs = _asMapList(resNode['song'])
        .map((s) => parseSong(config, s))
        .toList(growable: false);

    final songsByAlbumId = <String, List<TrackModel>>{};
    for (final s in songs) {
      songsByAlbumId.putIfAbsent(s.albumId, () => []).add(s);
    }

    final albums = <AlbumModel>[];
    final seenAlbumIds = <String>{};
    for (final rawAlbum in _asMapList(resNode['album'])) {
      final parsed = parseAlbumSummary(config, rawAlbum, tracks: const []);
      final matchedTracks = List<TrackModel>.from(
        songsByAlbumId[parsed.id] ?? const <TrackModel>[],
      )..sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
      albums.add(parsed.copyWith(tracks: matchedTracks));
      seenAlbumIds.add(parsed.id);
    }

    // 补充仅出现在 song 节点中的专辑聚合
    for (final entry in songsByAlbumId.entries) {
      if (seenAlbumIds.contains(entry.key) || entry.value.isEmpty) continue;
      final list = List<TrackModel>.from(entry.value)
        ..sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
      final first = list.first;
      albums.add(
        AlbumModel(
          id: entry.key,
          sourceType: AudioSourceType.subsonic,
          title: first.album,
          artist: first.artist,
          artworkPath: first.artworkPath,
          coverPrimary: first.coverPrimary,
          coverSecondary: first.coverSecondary,
          tracks: list,
        ),
      );
    }

    final artists = _asMapList(resNode['artist']).map((rawArtist) {
      final rawId = '${rawArtist['id'] ?? rawArtist['name'] ?? 'artist'}';
      final name = (rawArtist['name'] as String?) ?? '未知艺术家';
      final artistAlbums =
          albums.where((a) => a.artist == name).toList(growable: false);
      final artistTracks =
          songs.where((t) => t.artist == name).toList(growable: false);
      return ArtistModel(
        id: toNamespacedId('artist-$rawId'),
        sourceType: AudioSourceType.subsonic,
        name: name,
        albums: artistAlbums,
        tracks: artistTracks,
      );
    }).toList(growable: false);

    return SubsonicCatalogSlice(
      albums: albums,
      songs: songs,
      artists: artists,
    );
  }

  /// 拉取服务器歌单及歌单内曲目 (`getPlaylists.view` + `getPlaylist.view`)
  Future<(List<PlaylistModel>, List<TrackModel>)> fetchPlaylistsWithTracks(
    SubsonicConfig config,
  ) async {
    final resp = await requestJson(config, 'getPlaylists');
    final container = resp['playlists'];
    if (container is! Map<String, dynamic>) {
      return (const <PlaylistModel>[], const <TrackModel>[]);
    }
    final rawPlaylists = _asMapList(container['playlist']);
    final playlists = <PlaylistModel>[];
    final discoveredTracks = <TrackModel>[];

    for (final rawPl in rawPlaylists) {
      final rawId = '${rawPl['id'] ?? ''}';
      if (rawId.isEmpty) continue;
      final name = (rawPl['name'] as String?) ?? 'Subsonic 歌单';
      final comment = rawPl['comment'] as String?;
      final trackIds = <String>[];
      try {
        final detailResp =
            await requestJson(config, 'getPlaylist', {'id': rawId});
        final plNode = detailResp['playlist'];
        if (plNode is Map<String, dynamic>) {
          for (final entry in _asMapList(plNode['entry'])) {
            final track = parseSong(config, entry);
            trackIds.add(track.id);
            discoveredTracks.add(track);
          }
        }
      } catch (_) {}

      playlists.add(
        PlaylistModel(
          id: toNamespacedId('pl-$rawId'),
          sourceType: AudioSourceType.subsonic,
          name: name,
          description: comment,
          trackIds: trackIds,
        ),
      );
    }
    return (playlists, discoveredTracks);
  }

  /// 获取单曲 LRC 歌词：优先使用 OpenSubsonic `getLyricsBySongId.view`，回退 `getLyrics.view`
  Future<String?> fetchLyrics(
    SubsonicConfig config,
    TrackModel track,
  ) async {
    final rawSongId = toRawId(track.id);

    // 1. OpenSubsonic 扩展：结构化毫秒同步歌词
    try {
      final resp = await requestJson(
        config,
        'getLyricsBySongId',
        {'id': rawSongId},
      );
      final formatted = parseOpenSubsonicLyricsList(resp['lyricsList']);
      if (formatted != null && formatted.trim().isNotEmpty) {
        return formatted;
      }
    } catch (_) {}

    // 2. 传统 Subsonic 接口：按歌手与曲名查询文本/LRC 歌词
    try {
      final resp = await requestJson(config, 'getLyrics', {
        'artist': track.artist,
        'title': track.title,
      });
      final lyricsNode = resp['lyrics'];
      if (lyricsNode is Map<String, dynamic>) {
        final val = (lyricsNode['value'] as String?)?.trim();
        if (val != null && val.isNotEmpty) {
          return _normalizePlainLyricsIfNeeded(val);
        }
      }
    } catch (_) {}

    return null;
  }

  /// 下载音频流原始字节（供离线缓存落盘）
  Future<Uint8List> downloadAudioBytes(String streamUrl) async {
    final resp = await _client
        .get(Uri.parse(streamUrl))
        .timeout(const Duration(seconds: 45));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('下载失败 (HTTP ${resp.statusCode})');
    }
    return resp.bodyBytes;
  }

  /// 将 OpenSubsonic `lyricsList.structuredLyrics` 转换为标准 `[mm:ss.xx]` LRC 字符串
  static String? parseOpenSubsonicLyricsList(Object? lyricsListNode) {
    if (lyricsListNode is! Map<String, dynamic>) return null;
    final structured = _asMapList(lyricsListNode['structuredLyrics']);
    if (structured.isEmpty) return null;

    // 优先选择 synced == true 的时间轴歌词
    Map<String, dynamic> chosen = structured.first;
    for (final item in structured) {
      if (item['synced'] == true) {
        chosen = item;
        break;
      }
    }

    final lines = _asMapList(chosen['line']);
    if (lines.isEmpty) return null;
    final isSynced = chosen['synced'] == true;
    final offsetMs = (chosen['offset'] as num?)?.toInt() ?? 0;

    final buf = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final text = ((line['value'] as String?) ?? '').trim();
      final rawStart = (line['start'] as num?)?.toInt();
      final effectiveMs = isSynced && rawStart != null
          ? (rawStart - offsetMs).clamp(0, 36000000)
          : i * 4000;
      buf.writeln('${_formatLrcTimestamp(effectiveMs)}$text');
    }
    return buf.toString().trim();
  }

  static String _normalizePlainLyricsIfNeeded(String raw) {
    if (RegExp(r'\[\d{1,2}:\d{2}').hasMatch(raw)) {
      return raw;
    }
    final lines = const LineSplitter()
        .convert(raw)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return raw;
    final buf = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      buf.writeln('${_formatLrcTimestamp(i * 4000)}${lines[i]}');
    }
    return buf.toString().trim();
  }

  static String _formatLrcTimestamp(int milliseconds) {
    final totalCentis = (milliseconds / 10).round();
    final minutes = (totalCentis ~/ 6000).toString().padLeft(2, '0');
    final seconds = ((totalCentis % 6000) ~/ 100).toString().padLeft(2, '0');
    final centis = (totalCentis % 100).toString().padLeft(2, '0');
    return '[$minutes:$seconds.$centis]';
  }

  AlbumModel parseAlbumSummary(
    SubsonicConfig config,
    Map<String, dynamic> json, {
    required List<TrackModel> tracks,
  }) {
    final rawId = '${json['id'] ?? json['albumId'] ?? 'unknown'}';
    final title =
        (json['name'] as String?) ?? (json['title'] as String?) ?? '未知专辑';
    final artist = (json['artist'] as String?) ?? '未知艺术家';
    final yearVal = json['year'];
    final year = yearVal != null ? '$yearVal' : '未知年份';
    final coverArtId = (json['coverArt'] ?? rawId).toString();
    final coverUrl = coverArtId.isNotEmpty
        ? config
            .buildEndpointUri('getCoverArt', {'id': coverArtId, 'size': '480'})
            .toString()
        : null;
    final palette = _paletteForKey(rawId);

    return AlbumModel(
      id: toNamespacedId(rawId),
      sourceType: AudioSourceType.subsonic,
      title: title,
      artist: artist,
      year: year,
      artworkPath: coverUrl,
      coverPrimary: palette.$1,
      coverSecondary: palette.$2,
      tracks: tracks,
    );
  }

  TrackModel parseSong(SubsonicConfig config, Map<String, dynamic> json) {
    final rawId = '${json['id'] ?? ''}';
    final rawAlbumId = '${json['albumId'] ?? json['parent'] ?? 'default-album'}';
    final title = (json['title'] as String?) ?? '未知曲目';
    final artist = (json['artist'] as String?) ?? '未知艺术家';
    final album = (json['album'] as String?) ?? '未分类专辑';
    final trackNo = (json['track'] as num?)?.toInt() ?? 1;
    final durSec = (json['duration'] as num?)?.toInt() ?? 210;
    final suffix = ((json['suffix'] as String?) ?? 'FLAC').toUpperCase();
    final coverArtId = json['coverArt']?.toString() ?? rawAlbumId;

    final streamUrl = config.buildEndpointUri('stream', {
      'id': rawId,
      'maxBitRate': '0',
    }).toString();

    final coverUrl = coverArtId.isNotEmpty
        ? config
            .buildEndpointUri('getCoverArt', {'id': coverArtId, 'size': '480'})
            .toString()
        : null;

    final palette = _paletteForKey(rawAlbumId);

    return TrackModel(
      id: toNamespacedId(rawId),
      sourceType: AudioSourceType.subsonic,
      title: title,
      artist: artist,
      album: album,
      albumId: toNamespacedId(rawAlbumId),
      trackNumber: trackNo,
      duration: Duration(seconds: durSec > 0 ? durSec : 210),
      uri: streamUrl,
      folderPath: json['path'] as String?,
      artworkPath: coverUrl,
      coverPrimary: palette.$1,
      coverSecondary: palette.$2,
      format: suffix,
    );
  }

  static List<Map<String, dynamic>> _asMapList(Object? node) {
    if (node is List) {
      return node.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    if (node is Map<String, dynamic>) {
      return [node];
    }
    return const [];
  }

  static (Color, Color) _paletteForKey(String seedKey) {
    const palettes = <(Color, Color)>[
      (Color(0xFF312E81), Color(0xFF818CF8)),
      (Color(0xFF1E3A8A), Color(0xFF38BDF8)),
      (Color(0xFF4C1D95), Color(0xFFC084FC)),
      (Color(0xFF065F46), Color(0xFF34D399)),
      (Color(0xFF7C2D12), Color(0xFFFB923C)),
      (Color(0xFF831843), Color(0xFFF472B6)),
    ];
    final idx = seedKey.hashCode.abs() % palettes.length;
    return palettes[idx];
  }

  static String _cleanError(Object error) {
    final raw = error.toString();
    if (raw.startsWith('Exception: ')) {
      return raw.substring('Exception: '.length);
    }
    return raw;
  }
}
