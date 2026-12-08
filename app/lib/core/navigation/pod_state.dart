import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../sources/catalog_source_adapters.dart';
import '../../sources/local/local_library_store.dart';
import '../../sources/local/local_music_scanner.dart';
import '../audio/audio_contracts.dart';
import '../input/pod_input_bus.dart';
import '../models/audio_models.dart';
import '../skin/skin_model.dart';

export '../models/audio_models.dart';

/// 菜单页面类型
enum PodPageType {
  mainMenu,
  musicMenu,
  playlists,
  playlistTracks,
  artists,
  artistTracks,
  albums,
  albumTracks,
  songs,
  folders,
  folderTracks,
  switchSource,
  albumFlow,
  voiceMemos,
  nowPlaying,
  queue,
  settings,
  skinPicker,
}

class PodMenuItem {
  final String title;
  final String? trailing;
  final bool hasChevron;
  final VoidCallback onSelect;

  const PodMenuItem({
    required this.title,
    this.trailing,
    this.hasChevron = true,
    required this.onSelect,
  });
}

class _MenuFrame {
  final PodPageType pageType;
  final String title;
  final Object? contextData;
  int selectedIndex;

  _MenuFrame({
    required this.pageType,
    required this.title,
    this.contextData,
  }) : selectedIndex = 0;
}

/// 核心交互状态机：连接 PodInputBus、经典 iPod 导航栈与多音源隔离的播放会话
class PodController extends ChangeNotifier {
  final PodInputBus inputBus;
  final SkinController skinController;
  final PlayerEngine playerEngine;
  final LocalAudioSourceAdapter localSourceAdapter;
  final LocalLibraryStore libraryStore;
  late final LocalMusicScanner musicScanner;
  late final Map<AudioSourceType, AudioSourceAdapter> _adapters;

  bool _isScanningLocal = false;
  String? _lastScanMessage;
  late final Future<void> ready;

  late final StreamSubscription<PodInputAction> _inputSub;
  late final StreamSubscription<Duration> _posSub;
  late final StreamSubscription<Duration?> _durSub;
  late final StreamSubscription<bool> _playingSub;
  late final StreamSubscription<void> _completedSub;

  final List<_MenuFrame> _stack = [
    _MenuFrame(pageType: PodPageType.mainMenu, title: 'UltraPod'),
  ];
  bool _lastTransitionIsPush = true;

  AudioSourceType _activeSource = AudioSourceType.local;
  bool _showLyrics = false;
  bool _isRecordingMemo = false;
  int _recordingSeconds = 0;
  Timer? _recordTimer;

  // 多音源严格隔离存储（曲库、歌单、文件夹、红心收藏、播放队列与断点进度）
  final Map<AudioSourceType, List<AlbumModel>> _albumsBySource = {};
  final Map<AudioSourceType, List<ArtistModel>> _artistsBySource = {};
  final Map<AudioSourceType, List<PlaylistModel>> _playlistsBySource = {};
  final Map<AudioSourceType, Map<String, List<TrackModel>>> _foldersBySource = {};
  final Map<AudioSourceType, Set<String>> _favoritesBySource = {};
  final Map<AudioSourceType, PlaybackState> _playbackBySource = {};
  final Map<AudioSourceType, int> _albumFlowIndexBySource = {};

  final List<VoiceMemoModel> _memos = [
    VoiceMemoModel(
      id: 'memo-demo-1',
      title: '2026-12-06 灵感哼唱 #1',
      duration: const Duration(seconds: 42),
      createdAt: DateTime(2026, 12, 6, 2, 18),
      createdLabel: '今天 02:18',
      waveformPeaks: const [0.25, 0.55, 0.80, 0.45, 0.70, 0.35, 0.60],
    ),
    VoiceMemoModel(
      id: 'memo-demo-2',
      title: '会议纪要片段',
      duration: const Duration(minutes: 3, seconds: 15),
      createdAt: DateTime(2026, 12, 5, 19, 40),
      createdLabel: '昨天 19:40',
      waveformPeaks: const [0.40, 0.62, 0.50, 0.75, 0.38, 0.52, 0.44],
    ),
    VoiceMemoModel(
      id: 'memo-demo-3',
      title: '吉他和弦 Demo',
      duration: const Duration(minutes: 1, seconds: 8),
      createdAt: DateTime(2026, 12, 3, 14, 10),
      createdLabel: '12-03',
      waveformPeaks: const [0.30, 0.85, 0.65, 0.90, 0.48, 0.72, 0.34],
    ),
  ];

  PodController({
    required this.inputBus,
    required this.skinController,
    PlayerEngine? playerEngine,
    LocalAudioSourceAdapter? localAdapter,
    LocalLibraryStore? libraryStore,
    Map<AudioSourceType, AudioSourceAdapter>? adapters,
    bool autoPlayOnBoot = false,
  })  : playerEngine = playerEngine ?? SimulatedPlayerEngine(),
        localSourceAdapter = localAdapter ?? LocalAudioSourceAdapter(),
        libraryStore = libraryStore ?? LocalLibraryStore() {
    musicScanner = LocalMusicScanner(store: this.libraryStore);
    _adapters = adapters ??
        createDefaultSourceAdapters(localAdapter: localSourceAdapter);
    _bindStreams();
    ready = _bootstrapCatalogsSync(autoPlayOnBoot: autoPlayOnBoot);
  }

  void _bindStreams() {
    _inputSub = inputBus.stream.listen(_handleInput);
    _posSub = playerEngine.positionStream.listen((pos) {
      final cur = playbackState;
      _playbackBySource[_activeSource] = cur.copyWith(position: pos);
      notifyListeners();
    });
    _durSub = playerEngine.durationStream.listen((dur) {
      if (dur == null || dur.inMilliseconds <= 0) return;
      final cur = playbackState;
      _playbackBySource[_activeSource] = cur.copyWith(duration: dur);
      notifyListeners();
    });
    _playingSub = playerEngine.playingStream.listen((playing) {
      final cur = playbackState;
      if (cur.isPlaying != playing) {
        _playbackBySource[_activeSource] = cur.copyWith(isPlaying: playing);
        notifyListeners();
      }
    });
    _completedSub = playerEngine.completedStream.listen((_) {
      _onTrackCompleted();
    });
  }

  Future<void> _bootstrapCatalogsSync({required bool autoPlayOnBoot}) async {
    // 第一阶段：先加载各音源初始曲库，确保首帧 UI 与同步访问零空态闪烁
    for (final src in AudioSourceType.values) {
      await reloadSourceCatalog(src, notify: false);
    }
    notifyListeners();

    // 第二阶段：异步挂载 SQLite 本地索引缓存并热替换本地曲库
    try {
      await libraryStore.init();
      final cachedTracks = await libraryStore.loadAllTracks();
      if (cachedTracks.isNotEmpty) {
        localSourceAdapter.setScannedTracks(cachedTracks);
        _favoritesBySource[AudioSourceType.local] = {
          for (final t in cachedTracks)
            if (t.isFavorite) t.id,
        };
        _playbackBySource.remove(AudioSourceType.local);
        await reloadSourceCatalog(AudioSourceType.local, notify: false);
      }
    } catch (_) {
      // 忽略无权限环境，回退内置演示曲库
    }

    final initialState = playbackState;
    final track = initialState.currentTrack;
    if (track != null) {
      await playerEngine.loadTrack(
        track,
        initialPosition: initialState.position,
        autoPlay: autoPlayOnBoot,
      );
    }
    notifyListeners();
  }

  bool get isScanningLocal => _isScanningLocal;
  String? get lastScanMessage => _lastScanMessage;

  /// 直接扫描指定本地文件夹路径并同步更新 SQLite 索引与本地曲库
  Future<int> scanDirectoryDirect(String directoryPath) async {
    _isScanningLocal = true;
    notifyListeners();
    try {
      final tracks = await musicScanner.scanDirectoryAndCache(directoryPath);
      if (tracks.isNotEmpty) {
        localSourceAdapter.mergeScannedTracks(tracks);
        _playbackBySource.remove(AudioSourceType.local);
        await reloadSourceCatalog(AudioSourceType.local, notify: false);
      }
      _lastScanMessage = tracks.isEmpty
          ? '目录未发现支持的音频'
          : '已扫描并索引 ${tracks.length} 首本地音乐';
      return tracks.length;
    } finally {
      _isScanningLocal = false;
      notifyListeners();
    }
  }

  /// 调起文件夹选择器扫描本地音乐目录并写入 SQLite 缓存
  Future<void> scanLocalFolder() async {
    if (_isScanningLocal) return;
    _isScanningLocal = true;
    _lastScanMessage = '正在扫描本地音乐...';
    notifyListeners();
    try {
      final summary = await musicScanner.pickDirectoryAndScan();
      if (summary != null) {
        final allCached = await libraryStore.loadAllTracks();
        if (allCached.isNotEmpty) {
          localSourceAdapter.setScannedTracks(allCached);
          _playbackBySource.remove(AudioSourceType.local);
          await reloadSourceCatalog(AudioSourceType.local, notify: false);
        }
        _lastScanMessage = summary.message;
      } else {
        _lastScanMessage = null;
      }
    } finally {
      _isScanningLocal = false;
      notifyListeners();
    }
  }

  /// 调起多文件选择器导入本地音频文件并写入 SQLite 缓存
  Future<void> importLocalAudioFiles() async {
    if (_isScanningLocal) return;
    _isScanningLocal = true;
    _lastScanMessage = '正在解析音频标签与封面...';
    notifyListeners();
    try {
      final summary = await musicScanner.pickFilesAndImport();
      if (summary != null) {
        final allCached = await libraryStore.loadAllTracks();
        if (allCached.isNotEmpty) {
          localSourceAdapter.setScannedTracks(allCached);
          _playbackBySource.remove(AudioSourceType.local);
          await reloadSourceCatalog(AudioSourceType.local, notify: false);
        }
        _lastScanMessage = summary.message;
      } else {
        _lastScanMessage = null;
      }
    } finally {
      _isScanningLocal = false;
      notifyListeners();
    }
  }

  /// 清空本地扫描 SQLite 缓存，恢复预置演示曲库
  Future<void> clearScannedLocalLibrary() async {
    await libraryStore.clearTracks();
    localSourceAdapter.setScannedTracks(const []);
    _playbackBySource.remove(AudioSourceType.local);
    await reloadSourceCatalog(AudioSourceType.local, notify: false);
    _lastScanMessage = '已清空本地索引缓存';
    notifyListeners();
  }

  /// 重新加载指定音源的曲库并保持该音源独立的会话与收藏隔离
  Future<void> reloadSourceCatalog(
    AudioSourceType source, {
    bool notify = true,
  }) async {
    final adapter = _adapters[source];
    if (adapter == null) return;

    final albums = await adapter.fetchAlbums();
    final artists = await adapter.fetchArtists();
    final playlists = await adapter.fetchPlaylists();
    final folders = await adapter.fetchFolders();
    final allTracks = albums.expand((a) => a.tracks).toList(growable: false);

    final favSet = _favoritesBySource.putIfAbsent(source, () {
      return allTracks.isNotEmpty ? {allTracks.first.id} : <String>{};
    });

    final decoratedAlbums = albums
        .map(
          (album) => album.copyWith(
            tracks: album.tracks
                .map((t) => t.copyWith(isFavorite: favSet.contains(t.id)))
                .toList(growable: false),
          ),
        )
        .toList(growable: false);

    _albumsBySource[source] = decoratedAlbums;
    _artistsBySource[source] = artists;
    _playlistsBySource[source] = playlists;
    _foldersBySource[source] = folders;
    _albumFlowIndexBySource.putIfAbsent(source, () => 0);

    final decoratedTracks =
        decoratedAlbums.expand((a) => a.tracks).toList(growable: false);

    final existingState = _playbackBySource[source];
    if (existingState == null || existingState.queue.isEmpty) {
      final firstTrack = decoratedTracks.isNotEmpty ? decoratedTracks.first : null;
      _playbackBySource[source] = PlaybackState(
        sourceType: source,
        queue: decoratedTracks,
        currentIndex: 0,
        isPlaying: false,
        position: source == AudioSourceType.local && firstTrack != null
            ? Duration(
                milliseconds:
                    (firstTrack.duration.inMilliseconds * 0.36).round(),
              )
            : Duration.zero,
        duration: firstTrack?.duration ?? const Duration(seconds: 228),
      );
    } else {
      // 更新队列中同 ID 曲目的最新元数据与收藏状态
      final trackMap = {for (final t in decoratedTracks) t.id: t};
      final refreshedQueue = existingState.queue
          .map((q) => trackMap[q.id] ?? q.copyWith(isFavorite: favSet.contains(q.id)))
          .toList(growable: false);
      _playbackBySource[source] = existingState.copyWith(queue: refreshedQueue);
    }

    if (notify) {
      notifyListeners();
    }
  }

  PodPageType get currentPage => _stack.last.pageType;
  String get currentTitle => _stack.last.title;
  int get selectedIndex => _stack.last.selectedIndex;
  int get stackDepth => _stack.length;
  bool get lastTransitionIsPush => _lastTransitionIsPush;
  AudioSourceType get activeSource => _activeSource;
  AudioSourceAdapter get activeAdapter => _adapters[_activeSource]!;
  SourceCapabilities get activeCapabilities => activeAdapter.getCapabilities();

  PlaybackState get playbackState =>
      _playbackBySource[_activeSource] ??
      PlaybackState(sourceType: _activeSource);

  /// 读取任意音源的独立播放状态（用于多音源隔离校验与预览）
  PlaybackState playbackStateFor(AudioSourceType source) =>
      _playbackBySource[source] ?? PlaybackState(sourceType: source);

  bool get isPlaying => playbackState.isPlaying;
  bool get showLyrics => _showLyrics;
  bool get isRecordingMemo => _isRecordingMemo;
  int get recordingSeconds => _recordingSeconds;
  double get progress => playbackState.progress;
  Duration get position => playbackState.position;
  Duration get duration => playbackState.effectiveDuration;
  double get speed => playbackState.speed;
  RepeatMode get repeatMode => playbackState.repeatMode;
  int get albumFlowIndex => _albumFlowIndexBySource[_activeSource] ?? 0;
  List<VoiceMemoModel> get memos => List.unmodifiable(_memos);

  List<AlbumModel> get currentAlbums =>
      _albumsBySource[_activeSource] ?? const [];

  List<ArtistModel> get currentArtists =>
      _artistsBySource[_activeSource] ?? const [];

  List<PlaylistModel> get currentPlaylists {
    final favIds = (_favoritesBySource[_activeSource] ?? const <String>{}).toList();
    final builtinFav = PlaylistModel(
      id: '${_activeSource.name}-favorites',
      sourceType: _activeSource,
      name: '${_activeSource.label} 红心收藏',
      description: '当前音源独立收藏曲目',
      trackIds: favIds,
      isBuiltinFavorite: true,
    );
    return [builtinFav, ...(_playlistsBySource[_activeSource] ?? const [])];
  }

  List<TrackModel> get currentTracks =>
      currentAlbums.expand((a) => a.tracks).toList(growable: false);

  AlbumModel get playingAlbum {
    final current = playbackState.currentTrack;
    final albums = currentAlbums;
    if (albums.isEmpty) {
      return AlbumModel(
        id: 'empty',
        sourceType: _activeSource,
        title: _activeSource.label,
        artist: '暂无曲目',
        tracks: const [],
      );
    }
    if (current != null) {
      for (final album in albums) {
        if (album.id == current.albumId) return album;
      }
      return AlbumModel(
        id: current.albumId,
        sourceType: current.sourceType,
        title: current.album,
        artist: current.artist,
        artworkBytes: current.artworkBytes,
        artworkPath: current.artworkPath,
        coverPrimary: current.coverPrimary,
        coverSecondary: current.coverSecondary,
        tracks: [current],
      );
    }
    return albums.first;
  }

  TrackModel? get playingTrack =>
      playbackState.currentTrack ??
      (currentTracks.isNotEmpty ? currentTracks.first : null);

  String get playingTrackTitle => playingTrack?.title ?? '未在播放';

  /// 切换激活音源：保存原音源队列与断点进度，恢复目标音源独立会话
  Future<void> switchSource(AudioSourceType target) async {
    if (target == _activeSource) return;
    if (playbackState.isPlaying) {
      await playerEngine.pause();
      _playbackBySource[_activeSource] =
          playbackState.copyWith(isPlaying: false);
    }

    _activeSource = target;
    _showLyrics = false;

    final targetState = playbackState;
    final targetTrack = targetState.currentTrack;
    if (targetTrack != null) {
      await playerEngine.loadTrack(
        targetTrack,
        initialPosition: targetState.position,
        autoPlay: false,
      );
      await playerEngine.setSpeed(targetState.speed);
    }
    notifyListeners();
  }

  /// 切换当前曲目的红心收藏状态（严格按音源隔离）
  void toggleFavorite(TrackModel track) {
    final set = _favoritesBySource.putIfAbsent(track.sourceType, () => <String>{});
    final nowFav = !set.contains(track.id);
    if (nowFav) {
      set.add(track.id);
    } else {
      set.remove(track.id);
    }
    final albums = _albumsBySource[track.sourceType] ?? const [];
    _albumsBySource[track.sourceType] = albums
        .map(
          (a) => a.copyWith(
            tracks: a.tracks
                .map((t) => t.id == track.id ? t.copyWith(isFavorite: nowFav) : t)
                .toList(growable: false),
          ),
        )
        .toList(growable: false);

    final state = playbackStateFor(track.sourceType);
    _playbackBySource[track.sourceType] = state.copyWith(
      queue: state.queue
          .map((t) => t.id == track.id ? t.copyWith(isFavorite: nowFav) : t)
          .toList(growable: false),
    );
    if (track.sourceType == AudioSourceType.local) {
      libraryStore.updateTrackFavorite(track.id, nowFav);
    }
    notifyListeners();
  }

  List<PodMenuItem> currentItems() {
    final frame = _stack.last;
    switch (frame.pageType) {
      case PodPageType.mainMenu:
        return [
          PodMenuItem(
            title: '音乐',
            trailing: _activeSource.badge,
            onSelect: () => _push(PodPageType.musicMenu, '音乐'),
          ),
          PodMenuItem(
            title: 'Album Flow',
            onSelect: () => _push(PodPageType.albumFlow, 'Album Flow'),
          ),
          PodMenuItem(
            title: '语音备忘录',
            trailing: '${_memos.length}',
            onSelect: () => _push(PodPageType.voiceMemos, '语音备忘录'),
          ),
          PodMenuItem(
            title: '正在播放',
            onSelect: () => _push(PodPageType.nowPlaying, '正在播放'),
          ),
          PodMenuItem(
            title: '设置',
            onSelect: () => _push(PodPageType.settings, '设置'),
          ),
        ];

      case PodPageType.musicMenu:
        final caps = activeCapabilities;
        return [
          PodMenuItem(
            title: '播放列表',
            trailing: '${currentPlaylists.length}',
            onSelect: () => _push(PodPageType.playlists, '播放列表'),
          ),
          PodMenuItem(
            title: '艺术家',
            trailing: '${currentArtists.length}',
            onSelect: () => _push(PodPageType.artists, '艺术家'),
          ),
          PodMenuItem(
            title: '专辑',
            trailing: '${currentAlbums.length}',
            onSelect: () => _push(PodPageType.albums, '专辑'),
          ),
          PodMenuItem(
            title: '歌曲',
            trailing: '${currentTracks.length}',
            onSelect: () => _push(PodPageType.songs, '歌曲'),
          ),
          if (caps.supportsFolderBrowse)
            PodMenuItem(
              title: '文件夹',
              trailing: '${(_foldersBySource[_activeSource] ?? const {}).length}',
              onSelect: () => _push(PodPageType.folders, '文件夹'),
            ),
          if (caps.supportsLocalScan) ...[
            PodMenuItem(
              title: _isScanningLocal ? '正在扫描音乐...' : '+ 扫描音乐文件夹',
              hasChevron: false,
              onSelect: scanLocalFolder,
            ),
            PodMenuItem(
              title: '+ 导入本地音频文件',
              hasChevron: false,
              onSelect: importLocalAudioFiles,
            ),
            if (localSourceAdapter.hasScannedTracks)
              PodMenuItem(
                title: '清空本地索引缓存',
                trailing: '${localSourceAdapter.scannedTracks.length} 首',
                hasChevron: false,
                onSelect: clearScannedLocalLibrary,
              ),
          ],
          PodMenuItem(
            title: '播放队列',
            trailing: '${playbackState.queue.length}',
            onSelect: () => _push(PodPageType.queue, '播放队列'),
          ),
          PodMenuItem(
            title: '切换音源',
            trailing: _activeSource.label,
            onSelect: () => _push(PodPageType.switchSource, '切换音源'),
          ),
        ];

      case PodPageType.playlists:
        return currentPlaylists.map((playlist) {
          return PodMenuItem(
            title: playlist.name,
            trailing: '${playlist.trackIds.length}',
            onSelect: () => _push(
              PodPageType.playlistTracks,
              playlist.name,
              contextData: playlist.id,
            ),
          );
        }).toList();

      case PodPageType.playlistTracks:
        final playlistId = frame.contextData as String?;
        final playlist = currentPlaylists.firstWhere(
          (p) => p.id == playlistId,
          orElse: () => currentPlaylists.first,
        );
        final trackMap = {for (final t in currentTracks) t.id: t};
        final tracks = playlist.trackIds
            .map((id) => trackMap[id])
            .whereType<TrackModel>()
            .toList();
        if (tracks.isEmpty) {
          return [
            PodMenuItem(
              title: '暂无曲目',
              hasChevron: false,
              onSelect: () {},
            ),
          ];
        }
        return List.generate(tracks.length, (i) {
          final track = tracks[i];
          return PodMenuItem(
            title: track.title,
            trailing: track.artist,
            hasChevron: false,
            onSelect: () => playQueue(tracks, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.artists:
        return currentArtists.map((artist) {
          return PodMenuItem(
            title: artist.name,
            trailing: '${artist.trackCount} 首',
            onSelect: () => _push(
              PodPageType.artistTracks,
              artist.name,
              contextData: artist.name,
            ),
          );
        }).toList();

      case PodPageType.artistTracks:
        final artistName = frame.contextData as String?;
        final tracks = currentTracks
            .where((t) => t.artist == artistName)
            .toList(growable: false);
        return List.generate(tracks.length, (i) {
          final track = tracks[i];
          return PodMenuItem(
            title: track.title,
            trailing: track.album,
            hasChevron: false,
            onSelect: () => playQueue(tracks, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.albums:
        return currentAlbums.map((album) {
          return PodMenuItem(
            title: album.title,
            trailing: album.year,
            onSelect: () => _push(
              PodPageType.albumTracks,
              album.title,
              contextData: album.id,
            ),
          );
        }).toList();

      case PodPageType.albumTracks:
        final albumId = frame.contextData as String?;
        final album = currentAlbums.firstWhere(
          (a) => a.id == albumId,
          orElse: () => playingAlbum,
        );
        return List.generate(album.tracks.length, (i) {
          final track = album.tracks[i];
          return PodMenuItem(
            title: '${track.trackNumber.toString().padLeft(2, '0')}. ${track.title}',
            trailing: _formatDuration(track.duration),
            hasChevron: false,
            onSelect: () =>
                playQueue(album.tracks, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.songs:
        final tracks = currentTracks;
        return List.generate(tracks.length, (i) {
          final track = tracks[i];
          return PodMenuItem(
            title: track.title,
            trailing: track.isFavorite ? '♥ ${track.artist}' : track.artist,
            hasChevron: false,
            onSelect: () => playQueue(tracks, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.folders:
        final folders = _foldersBySource[_activeSource] ?? const {};
        return folders.entries.map((entry) {
          return PodMenuItem(
            title: entry.key,
            trailing: '${entry.value.length} 首',
            onSelect: () => _push(
              PodPageType.folderTracks,
              entry.key,
              contextData: entry.key,
            ),
          );
        }).toList();

      case PodPageType.folderTracks:
        final folderKey = frame.contextData as String?;
        final folders = _foldersBySource[_activeSource] ?? const {};
        final tracks = folders[folderKey] ?? const [];
        return List.generate(tracks.length, (i) {
          final track = tracks[i];
          return PodMenuItem(
            title: track.title,
            trailing: track.format,
            hasChevron: false,
            onSelect: () => playQueue(tracks, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.queue:
        final q = playbackState.queue;
        if (q.isEmpty) {
          return [
            PodMenuItem(
              title: '当前队列为空',
              hasChevron: false,
              onSelect: () {},
            ),
          ];
        }
        return List.generate(q.length, (i) {
          final track = q[i];
          final isCur = i == playbackState.currentIndex;
          return PodMenuItem(
            title: '${isCur ? "▶ " : ""}${track.title}',
            trailing: track.artist,
            hasChevron: false,
            onSelect: () => playQueue(q, startIndex: i, openNowPlaying: true),
          );
        });

      case PodPageType.switchSource:
        return AudioSourceType.values.map((src) {
          final saved = playbackStateFor(src);
          final hasResume = saved.position.inSeconds > 0;
          final badgeText = src == _activeSource
              ? '✓'
              : (hasResume ? _formatDuration(saved.position) : src.badge);
          return PodMenuItem(
            title: src.label,
            trailing: badgeText,
            hasChevron: false,
            onSelect: () {
              switchSource(src);
            },
          );
        }).toList();

      case PodPageType.voiceMemos:
        return [
          PodMenuItem(
            title: _isRecordingMemo
                ? '停止录音 (${_formatSec(_recordingSeconds)})'
                : '● 开始新录音',
            hasChevron: false,
            onSelect: _toggleMemoRecording,
          ),
          ..._memos.map(
            (m) => PodMenuItem(
              title: m.title,
              trailing: m.formattedDuration,
              hasChevron: false,
              onSelect: () {},
            ),
          ),
        ];

      case PodPageType.settings:
        return [
          PodMenuItem(
            title: '皮肤与外观',
            trailing: skinController.current.name.split(' ').first,
            onSelect: () => _push(PodPageType.skinPicker, '皮肤与外观'),
          ),
          PodMenuItem(
            title: '开发板全屏模式',
            trailing: skinController.hardwareFullScreenMode ? '开' : '关',
            hasChevron: false,
            onSelect: () {
              skinController.toggleHardwareMode();
              notifyListeners();
            },
          ),
          PodMenuItem(
            title: '循环模式',
            trailing: repeatMode.label,
            hasChevron: false,
            onSelect: cycleRepeatMode,
          ),
          PodMenuItem(
            title: '播放倍速',
            trailing: activeCapabilities.supportsPlaybackSpeed
                ? '${speed.toStringAsFixed(1)}x'
                : '不支持',
            hasChevron: false,
            onSelect: () {
              if (!activeCapabilities.supportsPlaybackSpeed) return;
              final next = speed >= 2.0 ? 0.5 : (speed + 0.5);
              setPlaybackSpeed(next);
            },
          ),
        ];

      case PodPageType.skinPicker:
        final skinItems = List.generate(skinController.skins.length, (i) {
          final s = skinController.skins[i];
          final active = s.id == skinController.current.id;
          return PodMenuItem(
            title: s.name,
            trailing: active ? '✓' : (s.isBuiltin ? '' : 'ZIP'),
            hasChevron: false,
            onSelect: () {
              skinController.selectSkin(i);
              notifyListeners();
            },
          );
        });
        return [
          ...skinItems,
          PodMenuItem(
            title: '+ 导入 .upskin 皮肤包',
            hasChevron: false,
            onSelect: () async {
              await skinController.pickAndImportUpskinFile();
              notifyListeners();
            },
          ),
          PodMenuItem(
            title: '+ 载入示例琥珀 .upskin',
            hasChevron: false,
            onSelect: () async {
              await skinController.importSampleUpskin(persist: true);
              notifyListeners();
            },
          ),
          if (!skinController.current.isBuiltin)
            PodMenuItem(
              title: '移除当前自定义皮肤',
              hasChevron: false,
              onSelect: () async {
                await skinController.removeCustomSkin(skinController.current.id);
                final maxIdx = currentItems().length - 1;
                if (_stack.last.selectedIndex > maxIdx && maxIdx >= 0) {
                  _stack.last.selectedIndex = maxIdx;
                }
                notifyListeners();
              },
            ),
        ];

      case PodPageType.albumFlow:
      case PodPageType.nowPlaying:
        return const [];
    }
  }

  /// 装载并播放指定曲目队列（写入当前激活音源的独立会话）
  Future<void> playQueue(
    List<TrackModel> tracks, {
    int startIndex = 0,
    bool openNowPlaying = false,
  }) async {
    if (tracks.isEmpty) return;
    final idx = startIndex.clamp(0, tracks.length - 1);
    final shuffled = _buildShuffledOrder(tracks.length, anchorIndex: idx);
    final selected = tracks[idx];

    _playbackBySource[_activeSource] = playbackState.copyWith(
      queue: List<TrackModel>.unmodifiable(tracks),
      currentIndex: idx,
      position: Duration.zero,
      duration: selected.duration,
      isPlaying: true,
      shuffledOrder: shuffled,
      errorMessage: null,
    );

    if (openNowPlaying && currentPage != PodPageType.nowPlaying) {
      _push(PodPageType.nowPlaying, '正在播放');
    } else {
      notifyListeners();
    }

    await playerEngine.loadTrack(
      selected,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
    if (activeCapabilities.supportsPlaybackSpeed) {
      await playerEngine.setSpeed(playbackState.speed);
    }
  }

  void cycleRepeatMode() {
    final cur = playbackState;
    final nextMode =
        RepeatMode.values[(cur.repeatMode.index + 1) % RepeatMode.values.length];
    final shuffled = nextMode == RepeatMode.shuffle
        ? _buildShuffledOrder(cur.queue.length, anchorIndex: cur.currentIndex)
        : cur.shuffledOrder;
    _playbackBySource[_activeSource] = cur.copyWith(
      repeatMode: nextMode,
      shuffledOrder: shuffled,
    );
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double newSpeed) async {
    if (!activeCapabilities.supportsPlaybackSpeed) return;
    final clamped = (newSpeed.clamp(0.1, 2.0) * 10).round() / 10.0;
    _playbackBySource[_activeSource] = playbackState.copyWith(speed: clamped);
    await playerEngine.setSpeed(clamped);
    notifyListeners();
  }

  Future<void> seekByFractionDelta(double fractionDelta) async {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return;
    final nextProgress = (progress + fractionDelta).clamp(0.0, 0.995);
    final targetPos = Duration(milliseconds: (totalMs * nextProgress).round());
    _playbackBySource[_activeSource] =
        playbackState.copyWith(position: targetPos);
    notifyListeners();
    await playerEngine.seek(targetPos);
  }

  Future<void> togglePlayPause() async {
    final cur = playbackState;
    if (cur.isPlaying) {
      _playbackBySource[_activeSource] = cur.copyWith(isPlaying: false);
      notifyListeners();
      await playerEngine.pause();
    } else {
      final track = cur.currentTrack;
      if (track == null && currentTracks.isNotEmpty) {
        await playQueue(currentTracks, startIndex: 0);
        return;
      }
      _playbackBySource[_activeSource] = cur.copyWith(isPlaying: true);
      notifyListeners();
      await playerEngine.play();
    }
  }

  void _handleInput(PodInputAction action) {
    switch (action) {
      case PodInputAction.scrollNext:
        _onScroll(1);
        break;
      case PodInputAction.scrollPrev:
        _onScroll(-1);
        break;
      case PodInputAction.select:
        _onSelect();
        break;
      case PodInputAction.menu:
        _onMenu();
        break;
      case PodInputAction.longPressMenu:
        _lastTransitionIsPush = false;
        _stack
          ..clear()
          ..add(_MenuFrame(pageType: PodPageType.mainMenu, title: 'UltraPod'));
        notifyListeners();
        break;
      case PodInputAction.playPause:
        togglePlayPause();
        break;
      case PodInputAction.nextTrack:
        nextTrack();
        break;
      case PodInputAction.prevTrack:
        prevTrack();
        break;
    }
  }

  void _onScroll(int delta) {
    if (currentPage == PodPageType.albumFlow) {
      final len = currentAlbums.length;
      if (len == 0) return;
      _albumFlowIndexBySource[_activeSource] =
          (albumFlowIndex + delta).clamp(0, len - 1);
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.nowPlaying) {
      seekByFractionDelta(delta * 0.04);
      return;
    }
    final items = currentItems();
    if (items.isEmpty) return;
    final frame = _stack.last;
    frame.selectedIndex =
        (frame.selectedIndex + delta).clamp(0, items.length - 1);
    notifyListeners();
  }

  void _onSelect() {
    if (currentPage == PodPageType.albumFlow) {
      final albums = currentAlbums;
      if (albums.isEmpty) return;
      final focused = albums[albumFlowIndex.clamp(0, albums.length - 1)];
      playQueue(focused.tracks, startIndex: 0, openNowPlaying: true);
      return;
    }
    if (currentPage == PodPageType.nowPlaying) {
      _showLyrics = !_showLyrics;
      notifyListeners();
      return;
    }
    final items = currentItems();
    if (items.isEmpty) return;
    final idx = _stack.last.selectedIndex.clamp(0, items.length - 1);
    items[idx].onSelect();
  }

  void _onMenu() {
    if (_stack.length > 1) {
      _lastTransitionIsPush = false;
      _stack.removeLast();
      notifyListeners();
    }
  }

  void _push(PodPageType type, String title, {Object? contextData}) {
    _lastTransitionIsPush = true;
    _stack.add(
      _MenuFrame(pageType: type, title: title, contextData: contextData),
    );
    notifyListeners();
  }

  Future<void> _onTrackCompleted() async {
    final cur = playbackState;
    if (cur.queue.isEmpty) return;
    if (cur.repeatMode == RepeatMode.repeatOne) {
      await _jumpToQueueIndex(cur.currentIndex, autoPlay: true);
      return;
    }
    await nextTrack(fromAutoComplete: true);
  }

  Future<void> nextTrack({bool fromAutoComplete = false}) async {
    final cur = playbackState;
    if (cur.queue.isEmpty) return;

    if (cur.repeatMode == RepeatMode.shuffle && cur.queue.length > 1) {
      final order = cur.shuffledOrder.length == cur.queue.length
          ? cur.shuffledOrder
          : _buildShuffledOrder(cur.queue.length, anchorIndex: cur.currentIndex);
      final posInOrder = order.indexOf(cur.currentIndex);
      final nextOrderPos = (posInOrder + 1) % order.length;
      await _jumpToQueueIndex(order[nextOrderPos], autoPlay: cur.isPlaying || fromAutoComplete);
      return;
    }

    if (cur.currentIndex + 1 < cur.queue.length) {
      await _jumpToQueueIndex(
        cur.currentIndex + 1,
        autoPlay: cur.isPlaying || fromAutoComplete,
      );
    } else if (!fromAutoComplete || cur.repeatMode == RepeatMode.repeatAll) {
      await _jumpToQueueIndex(0, autoPlay: cur.isPlaying || fromAutoComplete);
    } else {
      // 顺序播放到队列末尾自动停止
      _playbackBySource[_activeSource] = cur.copyWith(
        isPlaying: false,
        position: Duration.zero,
      );
      await playerEngine.stop();
      notifyListeners();
    }
  }

  Future<void> prevTrack() async {
    final cur = playbackState;
    if (cur.queue.isEmpty) return;
    if (cur.position.inSeconds > 3) {
      _playbackBySource[_activeSource] = cur.copyWith(position: Duration.zero);
      notifyListeners();
      await playerEngine.seek(Duration.zero);
      return;
    }
    final prevIdx = (cur.currentIndex - 1 + cur.queue.length) % cur.queue.length;
    await _jumpToQueueIndex(prevIdx, autoPlay: cur.isPlaying);
  }

  Future<void> _jumpToQueueIndex(int index, {required bool autoPlay}) async {
    final cur = playbackState;
    if (cur.queue.isEmpty) return;
    final clamped = index.clamp(0, cur.queue.length - 1);
    final track = cur.queue[clamped];
    _playbackBySource[_activeSource] = cur.copyWith(
      currentIndex: clamped,
      position: Duration.zero,
      duration: track.duration,
      isPlaying: autoPlay,
    );
    notifyListeners();
    await playerEngine.loadTrack(
      track,
      initialPosition: Duration.zero,
      autoPlay: autoPlay,
    );
  }

  static List<int> _buildShuffledOrder(int length, {required int anchorIndex}) {
    if (length <= 0) return const [];
    final rest = <int>[
      for (var i = 0; i < length; i++)
        if (i != anchorIndex) i,
    ]..shuffle(math.Random());
    return [anchorIndex.clamp(0, length - 1), ...rest];
  }

  void _toggleMemoRecording() {
    if (_isRecordingMemo) {
      _recordTimer?.cancel();
      _memos.insert(
        0,
        VoiceMemoModel(
          id: 'memo-${DateTime.now().millisecondsSinceEpoch}',
          title: '新语音备忘 #${_memos.length + 1}',
          duration: Duration(seconds: _recordingSeconds),
          createdAt: DateTime.now(),
          createdLabel: '刚刚',
        ),
      );
      _isRecordingMemo = false;
      _recordingSeconds = 0;
    } else {
      _isRecordingMemo = true;
      _recordingSeconds = 0;
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _recordingSeconds++;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  static String _formatSec(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String _formatDuration(Duration d) => _formatSec(d.inSeconds);

  @override
  void dispose() {
    _inputSub.cancel();
    _posSub.cancel();
    _durSub.cancel();
    _playingSub.cancel();
    _completedSub.cancel();
    _recordTimer?.cancel();
    libraryStore.close();
    playerEngine.dispose();
    super.dispose();
  }
}
