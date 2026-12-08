import 'dart:convert';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';
import '../local/local_library_store.dart';

/// SoundCloud 公开音频流与基础浏览适配器（预留 Client ID 配置项并支持流地址解析）
class SoundCloudSourceAdapter extends AudioSourceAdapter {
  static const String clientIdSettingKey = 'soundcloud_client_id_v1';

  final LocalLibraryStore store;
  final Duration timeout;
  http.Client? _httpClient;

  String _clientId;
  bool _isSyncing = false;
  String _activeQuery = '';
  String? _lastStatusMessage;
  final List<AlbumModel> _remoteAlbums = [];

  SoundCloudSourceAdapter({
    LocalLibraryStore? store,
    http.Client? httpClient,
    String initialClientId = '',
    this.timeout = const Duration(seconds: 14),
  })  : store = store ?? LocalLibraryStore(),
        _clientId = initialClientId.trim() {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  @override
  AudioSourceType get sourceType => AudioSourceType.soundcloud;

  @override
  SourceCapabilities getCapabilities() {
    return const SourceCapabilities(
      canSearch: true,
      supportsLyrics: false,
      supportsOfflineCache: false,
      supportsPlaybackSpeed: true,
      supportsDirectControl: true,
      supportsQueueEdit: true,
    );
  }

  String get clientId => _clientId;
  bool get isConfigured => _clientId.isNotEmpty;
  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _remoteAlbums.isNotEmpty;
  String get activeQuery => _activeQuery;
  String? get lastStatusMessage => _lastStatusMessage;

  Future<void> restorePersistedState() async {
    try {
      final saved = await store.loadSetting(clientIdSettingKey);
      if (saved != null && saved.trim().isNotEmpty) {
        _clientId = saved.trim();
      }
    } catch (_) {}
  }

  Future<void> updateClientId(String newClientId, {bool persist = true}) async {
    _clientId = newClientId.trim();
    if (persist) {
      try {
        await store.saveSetting(
          clientIdSettingKey,
          _clientId.isEmpty ? null : _clientId,
        );
      } catch (_) {}
    }
  }

  /// 检索并同步 SoundCloud 公开音频流曲库
  Future<String> syncPublicTracks({
    String query = '',
    int limit = 20,
  }) async {
    if (!isConfigured) {
      _lastStatusMessage = '请先在音源配置中填写 SoundCloud Client ID';
      return _lastStatusMessage!;
    }
    if (_isSyncing) return '正在检索 SoundCloud 公开曲目...';

    _isSyncing = true;
    try {
      _activeQuery = query.trim();
      final effectiveQuery = _activeQuery.isEmpty ? 'lofi instrumental' : _activeQuery;
      final searchUri = Uri.https('api-v2.soundcloud.com', '/search/tracks', {
        'q': effectiveQuery,
        'client_id': _clientId,
        'limit': '$limit',
      });

      final resp = await _client.get(searchUri).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final decoded = jsonDecode(
        utf8.decode(resp.bodyBytes, allowMalformed: true),
      );
      final rawList = _extractTrackMaps(decoded);

      final parsedTracks = <TrackModel>[];
      for (var i = 0; i < rawList.length; i++) {
        final item = rawList[i];
        final track = await _parseAndResolveTrack(item, index: i + 1);
        if (track != null) {
          parsedTracks.add(track);
        }
      }

      if (parsedTracks.isEmpty) {
        _lastStatusMessage = '未找到可公开流式播放的 SoundCloud 曲目';
        return _lastStatusMessage!;
      }

      final albums = groupTracksIntoAlbums(sourceType, parsedTracks);
      _remoteAlbums
        ..clear()
        ..addAll(albums);
      _lastStatusMessage =
          'SoundCloud 已加载 ${parsedTracks.length} 首公开音频流';
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'SoundCloud 同步失败: $e';
      return _lastStatusMessage!;
    } finally {
      _isSyncing = false;
    }
  }

  Future<TrackModel?> _parseAndResolveTrack(
    Map<String, dynamic> json, {
    required int index,
  }) async {
    final id = '${json['id'] ?? index}';
    final title = (json['title'] as String?)?.trim() ?? 'SoundCloud Track';
    final userNode = json['user'];
    final artist = (userNode is Map<String, dynamic>)
        ? ((userNode['username'] as String?) ?? 'SoundCloud Creator')
        : ((json['username'] as String?) ?? 'SoundCloud Creator');
    final genre = ((json['genre'] as String?)?.trim().isNotEmpty == true)
        ? (json['genre'] as String).trim()
        : 'SoundCloud Stream';
    final durMs = (json['duration'] as num?)?.toInt() ?? 195000;

    // 高清化封面 URL (-large -> -t500x500)
    String? artUrl = (json['artwork_url'] as String?)?.trim();
    if (artUrl != null && artUrl.isNotEmpty) {
      artUrl = artUrl.replaceAll('-large.', '-t500x500.');
    }

    String? resolvedStreamUri = await _resolvePlayableStreamUrl(json);
    if (resolvedStreamUri == null || resolvedStreamUri.isEmpty) {
      return null;
    }

    return TrackModel(
      id: 'sc:$id',
      sourceType: AudioSourceType.soundcloud,
      title: title,
      artist: artist,
      album: genre,
      albumId: 'sc:genre:${genre.toLowerCase()}',
      trackNumber: index,
      duration: Duration(milliseconds: durMs > 0 ? durMs : 195000),
      uri: resolvedStreamUri,
      artworkPath: artUrl,
      coverPrimary: const Color(0xFF9A3412),
      coverSecondary: const Color(0xFFFF5500),
      format: 'MP3',
    );
  }

  Future<String?> _resolvePlayableStreamUrl(Map<String, dynamic> json) async {
    // 1. 兼容 v1 / 公开直连 stream_url
    final directStream = (json['stream_url'] as String?)?.trim();
    if (directStream != null && directStream.isNotEmpty) {
      final uri = Uri.parse(directStream);
      final qp = Map<String, String>.from(uri.queryParameters);
      qp.putIfAbsent('client_id', () => _clientId);
      return uri.replace(queryParameters: qp).toString();
    }

    // 2. 兼容 v2 media.transcodings (优先选取 progressive MP3 流，回退 HLS)
    final media = json['media'];
    if (media is Map<String, dynamic>) {
      final transcodings = (media['transcodings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList(growable: false) ??
          const [];
      if (transcodings.isNotEmpty) {
        Map<String, dynamic> chosen = transcodings.first;
        for (final t in transcodings) {
          final fmt = t['format'];
          if (fmt is Map && fmt['protocol'] == 'progressive') {
            chosen = t;
            break;
          }
        }
        final locatorUrl = (chosen['url'] as String?)?.trim();
        if (locatorUrl != null && locatorUrl.isNotEmpty) {
          try {
            final locUri = Uri.parse(locatorUrl);
            final qp = Map<String, String>.from(locUri.queryParameters)
              ..['client_id'] = _clientId;
            final resp = await _client
                .get(locUri.replace(queryParameters: qp))
                .timeout(timeout);
            if (resp.statusCode >= 200 && resp.statusCode < 300) {
              final body = jsonDecode(
                utf8.decode(resp.bodyBytes, allowMalformed: true),
              ) as Map<String, dynamic>;
              final finalUrl = (body['url'] as String?)?.trim();
              if (finalUrl != null && finalUrl.isNotEmpty) {
                return finalUrl;
              }
            }
          } catch (_) {}
        }
      }
    }
    return null;
  }

  static List<Map<String, dynamic>> _extractTrackMaps(Object? decoded) {
    if (decoded is List) {
      return decoded.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    if (decoded is Map<String, dynamic>) {
      final collection = decoded['collection'];
      if (collection is List) {
        return collection
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
      }
    }
    return const [];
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
        id: 'soundcloud-featured',
        sourceType: sourceType,
        name: _remoteAlbums.isNotEmpty ? 'SoundCloud 公开流精选' : 'SoundCloud 精选歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }

  static final List<AlbumModel> _demoAlbums = groupTracksIntoAlbums(
    AudioSourceType.soundcloud,
    const [
      TrackModel(
        id: 'sc1-t1',
        sourceType: AudioSourceType.soundcloud,
        title: 'Lo-Fi Rooftop',
        artist: 'Indie Waveform',
        album: 'Bedroom Beats Vol.1',
        albumId: 'sc1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        coverPrimary: Color(0xFF9A3412),
        coverSecondary: Color(0xFFFF5500),
      ),
      TrackModel(
        id: 'sc1-t2',
        sourceType: AudioSourceType.soundcloud,
        title: 'Tape Saturation',
        artist: 'Indie Waveform',
        album: 'Bedroom Beats Vol.1',
        albumId: 'sc1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        coverPrimary: Color(0xFF9A3412),
        coverSecondary: Color(0xFFFF5500),
      ),
      TrackModel(
        id: 'sc1-t3',
        sourceType: AudioSourceType.soundcloud,
        title: 'Cloud Demo',
        artist: 'Indie Waveform',
        album: 'Bedroom Beats Vol.1',
        albumId: 'sc1',
        trackNumber: 3,
        duration: Duration(seconds: 233),
        coverPrimary: Color(0xFF9A3412),
        coverSecondary: Color(0xFFFF5500),
      ),
    ],
  );
}
