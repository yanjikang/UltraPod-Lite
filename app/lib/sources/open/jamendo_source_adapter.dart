import 'dart:convert';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';
import '../local/local_library_store.dart';

/// Jamendo 开放独立音乐与电台流适配器（对接 Jamendo REST API v3.0）
class JamendoSourceAdapter extends AudioSourceAdapter {
  static const String clientIdSettingKey = 'jamendo_client_id_v1';

  final LocalLibraryStore store;
  final Duration timeout;
  http.Client? _httpClient;

  String _clientId;
  bool _isSyncing = false;
  String _activeQuery = '';
  String? _lastStatusMessage;
  final List<AlbumModel> _remoteAlbums = [];
  final List<TrackModel> _radioTracks = [];

  JamendoSourceAdapter({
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
  AudioSourceType get sourceType => AudioSourceType.jamendo;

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

  /// 拉取 Jamendo 独立音乐曲库与电台直播流 (`tracks` + `radios/stream`)
  Future<String> syncCatalogAndRadios({
    String query = '',
    int limit = 24,
  }) async {
    if (!isConfigured) {
      _lastStatusMessage = '请先在音源配置中填写 Jamendo Client ID';
      return _lastStatusMessage!;
    }
    if (_isSyncing) return '正在同步 Jamendo 曲库...';

    _isSyncing = true;
    try {
      _activeQuery = query.trim();
      final params = <String, String>{
        'client_id': _clientId,
        'format': 'json',
        'limit': '$limit',
        'audioformat': 'mp32',
        'order': 'popularity_week',
        if (_activeQuery.isNotEmpty) 'namesearch': _activeQuery,
      };
      final tracksUri = Uri.https('api.jamendo.com', '/v3.0/tracks/', params);
      final resp = await _client.get(tracksUri).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final decoded = jsonDecode(
        utf8.decode(resp.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final headers = decoded['headers'];
      if (headers is Map<String, dynamic> &&
          headers['status'] == 'failed') {
        throw Exception(headers['error_message'] ?? 'Client ID 无效或请求被拒绝');
      }

      final rawTracks = (decoded['results'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList(growable: false) ??
          const [];
      final parsedTracks = parseTracksResponse(rawTracks);

      // 同步拉取公开电台频道流（如 lounge / jazz / electronic）
      final radios = await _fetchRadioStreams();
      _radioTracks
        ..clear()
        ..addAll(radios);

      final grouped = groupTracksIntoAlbums(sourceType, parsedTracks);
      _remoteAlbums
        ..clear()
        ..addAll(grouped);

      if (_radioTracks.isNotEmpty) {
        _remoteAlbums.add(
          AlbumModel(
            id: 'jm:radios',
            sourceType: sourceType,
            title: 'Jamendo 独立音乐电台',
            artist: 'Jamendo Live Radio',
            year: 'LIVE',
            artworkPath: _radioTracks.first.artworkPath,
            coverPrimary: const Color(0xFF0F766E),
            coverSecondary: const Color(0xFF2DD4BF),
            tracks: List.unmodifiable(_radioTracks),
          ),
        );
      }

      _lastStatusMessage =
          'Jamendo 已加载 ${parsedTracks.length} 首单曲与 ${_radioTracks.length} 个电台流';
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'Jamendo 同步失败: $e';
      return _lastStatusMessage!;
    } finally {
      _isSyncing = false;
    }
  }

  Future<List<TrackModel>> _fetchRadioStreams() async {
    try {
      final radiosUri = Uri.https('api.jamendo.com', '/v3.0/radios/', {
        'client_id': _clientId,
        'format': 'json',
        'limit': '6',
      });
      final resp = await _client.get(radiosUri).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final root = jsonDecode(
        utf8.decode(resp.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final list = (root['results'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList(growable: false) ??
          const [];

      final radios = <TrackModel>[];
      var idx = 1;
      for (final item in list) {
        final name = (item['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        final dispName = (item['dispname'] as String?)?.trim() ?? name;
        String? streamUrl = (item['stream'] as String?)?.trim();
        if (streamUrl == null || streamUrl.isEmpty) {
          streamUrl = await _resolveSingleRadioStreamUrl(name);
        }
        if (streamUrl == null || streamUrl.isEmpty) continue;

        radios.add(
          TrackModel(
            id: 'jm:radio:$name',
            sourceType: AudioSourceType.jamendo,
            title: '$dispName Radio',
            artist: 'Jamendo Radio',
            album: 'Jamendo 独立音乐电台',
            albumId: 'jm:radios',
            trackNumber: idx++,
            duration: const Duration(hours: 1),
            uri: streamUrl,
            artworkPath: item['image'] as String?,
            coverPrimary: const Color(0xFF0F766E),
            coverSecondary: const Color(0xFF2DD4BF),
            format: 'LIVE',
          ),
        );
      }
      return radios;
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _resolveSingleRadioStreamUrl(String radioName) async {
    try {
      final streamUri = Uri.https('api.jamendo.com', '/v3.0/radios/stream/', {
        'client_id': _clientId,
        'format': 'json',
        'name': radioName,
      });
      final resp = await _client.get(streamUri).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final root = jsonDecode(
        utf8.decode(resp.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final results = (root['results'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList(growable: false) ??
          const [];
      if (results.isEmpty) return null;
      return (results.first['stream'] as String?)?.trim();
    } catch (_) {
      return null;
    }
  }

  static List<TrackModel> parseTracksResponse(
    List<Map<String, dynamic>> rawTracks,
  ) {
    final out = <TrackModel>[];
    for (var i = 0; i < rawTracks.length; i++) {
      final item = rawTracks[i];
      final id = '${item['id'] ?? i}';
      final streamUrl = (item['audio'] as String?)?.trim();
      if (streamUrl == null || streamUrl.isEmpty) continue;
      final title = (item['name'] as String?) ?? 'Jamendo Track';
      final artist = (item['artist_name'] as String?) ?? 'Indie Artist';
      final albumName =
          ((item['album_name'] as String?)?.trim().isNotEmpty == true)
              ? (item['album_name'] as String).trim()
              : 'Jamendo Singles';
      final rawAlbumId = '${item['album_id'] ?? albumName}';
      final durSec = (item['duration'] as num?)?.toInt() ?? 200;
      final pos = (item['position'] as num?)?.toInt() ?? (i + 1);
      final image =
          (item['album_image'] as String?) ?? (item['image'] as String?);

      out.add(
        TrackModel(
          id: 'jm:$id',
          sourceType: AudioSourceType.jamendo,
          title: title,
          artist: artist,
          album: albumName,
          albumId: 'jm:alb:$rawAlbumId',
          trackNumber: pos,
          duration: Duration(seconds: durSec > 0 ? durSec : 200),
          uri: streamUrl,
          artworkPath: image,
          coverPrimary: const Color(0xFF0F766E),
          coverSecondary: const Color(0xFF2DD4BF),
          format: 'MP3',
        ),
      );
    }
    return out;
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
    final playlists = <PlaylistModel>[
      PlaylistModel(
        id: 'jamendo-featured',
        sourceType: sourceType,
        name: _remoteAlbums.isNotEmpty ? 'Jamendo 独立精选' : 'Jamendo 精选歌单',
        trackIds: tracks
            .where((t) => t.albumId != 'jm:radios')
            .map((t) => t.id)
            .toList(),
      ),
    ];
    if (_radioTracks.isNotEmpty) {
      playlists.add(
        PlaylistModel(
          id: 'jamendo-radios',
          sourceType: sourceType,
          name: 'Jamendo 在线电台频道',
          description: '24h 独立音乐电台流',
          trackIds: _radioTracks.map((t) => t.id).toList(),
        ),
      );
    }
    return playlists;
  }

  static final List<AlbumModel> _demoAlbums = groupTracksIntoAlbums(
    AudioSourceType.jamendo,
    const [
      TrackModel(
        id: 'jm1-t1',
        sourceType: AudioSourceType.jamendo,
        title: 'Creative Horizon',
        artist: 'Jamendo Open Studio',
        album: 'Commons Instrumental',
        albumId: 'jm1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        coverPrimary: Color(0xFF0F766E),
        coverSecondary: Color(0xFF2DD4BF),
      ),
      TrackModel(
        id: 'jm1-t2',
        sourceType: AudioSourceType.jamendo,
        title: 'Acoustic Commons',
        artist: 'Jamendo Open Studio',
        album: 'Commons Instrumental',
        albumId: 'jm1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        coverPrimary: Color(0xFF0F766E),
        coverSecondary: Color(0xFF2DD4BF),
      ),
    ],
  );
}
