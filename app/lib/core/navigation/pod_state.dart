import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../features/voice_memos/voice_recorder_service.dart';
import '../../sources/apple_music/apple_music_source_adapter.dart';
import '../../sources/catalog_source_adapters.dart';
import '../../sources/local/local_library_store.dart';
import '../../sources/local/local_music_scanner.dart';
import '../../sources/open/internet_archive_adapter.dart';
import '../../sources/open/jamendo_source_adapter.dart';
import '../../sources/open/soundcloud_source_adapter.dart';
import '../../sources/relay/relay_source_adapter.dart';
import '../../sources/spotify/spotify_source_adapter.dart';
import '../../sources/subsonic/subsonic_auth.dart';
import '../../sources/subsonic/subsonic_client.dart';
import '../../sources/subsonic/subsonic_source_adapter.dart';
import '../artwork/artwork_cache_manager.dart';
import '../artwork/motion_artwork_manager.dart';
import '../audio/audio_contracts.dart';
import '../audio/just_audio_player_engine.dart';
import '../input/pod_input_bus.dart';
import '../input/wheel_text_input.dart';
import '../models/audio_models.dart';
import '../skin/skin_model.dart';

export '../artwork/artwork_cache_manager.dart';
export '../artwork/motion_artwork_manager.dart';
export '../input/wheel_text_input.dart';
export '../models/audio_models.dart';

/// 正在播放页面中心键三态浮层模式
enum NowPlayingOverlayMode {
  none,
  lyrics,
  controls,
}

/// 睡眠定时预设档位
enum SleepTimerPreset {
  off('关闭'),
  min15('15 分钟'),
  min30('30 分钟'),
  min45('45 分钟'),
  min60('60 分钟'),
  endOfTrack('播完本曲');

  final String label;
  const SleepTimerPreset(this.label);
}

/// 菜单页面类型
enum PodPageType {
  mainMenu,
  musicMenu,
  libraryManage,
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
  voiceMemoDetail,
  nowPlaying,
  queue,
  queueTrackActions,
  settings,
  sourceAccounts,
  subsonicSettings,
  appleMusicSettings,
  spotifySettings,
  openSourceSettings,
  relaySettings,
  wheelTextInput,
  speedControl,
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
  final VoiceRecorderEngine voiceRecorder;
  final LocalAudioSourceAdapter localSourceAdapter;
  final LocalLibraryStore libraryStore;
  final ArtworkCacheManager artworkCache;
  late final SubsonicSourceAdapter subsonicSourceAdapter;
  late final SpotifySourceAdapter spotifyAdapter;
  late final AppleMusicSourceAdapter appleMusicAdapter;
  late final InternetArchiveSourceAdapter internetArchiveAdapter;
  late final JamendoSourceAdapter jamendoAdapter;
  late final SoundCloudSourceAdapter soundCloudAdapter;
  late final RelaySourceAdapter neteaseAdapter;
  late final RelaySourceAdapter qqMusicAdapter;
  late final LocalMusicScanner musicScanner;
  late final Map<AudioSourceType, AudioSourceAdapter> _adapters;

  bool _isScanningLocal = false;
  bool _isDownloadingOffline = false;
  String? _lastScanMessage;
  String? _capabilityNotice;
  WheelTextInputSession? _wheelInputSession;
  late final Future<void> ready;

  late final StreamSubscription<PodInputAction> _inputSub;
  late final StreamSubscription<Duration> _posSub;
  late final StreamSubscription<Duration?> _durSub;
  late final StreamSubscription<bool> _playingSub;
  late final StreamSubscription<void> _completedSub;
  late final StreamSubscription<double> _memoAmpSub;
  final List<StreamSubscription<RemotePlaybackSnapshot>> _externalPlaybackSubs =
      [];

  final List<_MenuFrame> _stack = [
    _MenuFrame(pageType: PodPageType.mainMenu, title: 'UltraPod'),
  ];
  bool _lastTransitionIsPush = true;

  AudioSourceType _activeSource = AudioSourceType.local;
  NowPlayingOverlayMode _nowPlayingOverlay = NowPlayingOverlayMode.none;
  int _nowPlayingControlIndex = 0;
  bool _nowPlayingSpeedScrubLocked = false;
  bool _isFullScreenDynamicCover = false;
  final MotionArtworkManager motionArtworkManager = MotionArtworkManager();

  SleepTimerPreset _sleepPreset = SleepTimerPreset.off;
  Timer? _sleepTimer;

  bool _isRecordingMemo = false;
  bool _memoPreferWav = false;
  int _recordingSeconds = 0;
  final List<double> _liveRecordingPeaks = [];
  final List<double> _allRecordedPeaks = [];
  String? _playingMemoId;
  Duration _memoPlaybackPosition = Duration.zero;
  Timer? _recordTimer;

  // 多音源严格隔离存储（曲库、歌单、文件夹、红心收藏、播放队列与断点进度）
  final Map<AudioSourceType, List<AlbumModel>> _albumsBySource = {};
  final Map<AudioSourceType, List<ArtistModel>> _artistsBySource = {};
  final Map<AudioSourceType, List<PlaylistModel>> _playlistsBySource = {};
  final Map<AudioSourceType, Map<String, List<TrackModel>>> _foldersBySource = {};
  final Map<AudioSourceType, Set<String>> _favoritesBySource = {};
  final Map<AudioSourceType, PlaybackState> _playbackBySource = {};
  final Map<AudioSourceType, int> _albumFlowIndexBySource = {};
  final Map<AudioSourceType, String> _albumFlowFilterBySource = {};
  bool _albumFlowFlipped = false;
  int _albumFlowBackSelectedIndex = 0;
  DateTime _lastSessionPersistAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _engineLoadedTrackKey;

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
    VoiceRecorderEngine? voiceRecorder,
    LocalAudioSourceAdapter? localAdapter,
    SubsonicSourceAdapter? subsonicAdapter,
    SpotifySourceAdapter? spotifyAdapter,
    AppleMusicSourceAdapter? appleMusicAdapter,
    InternetArchiveSourceAdapter? internetArchiveAdapter,
    JamendoSourceAdapter? jamendoAdapter,
    SoundCloudSourceAdapter? soundCloudAdapter,
    RelaySourceAdapter? neteaseAdapter,
    RelaySourceAdapter? qqMusicAdapter,
    LocalLibraryStore? libraryStore,
    ArtworkCacheManager? artworkCache,
    Map<AudioSourceType, AudioSourceAdapter>? adapters,
    bool autoPlayOnBoot = false,
  })  : playerEngine = playerEngine ?? SimulatedPlayerEngine(),
        voiceRecorder = voiceRecorder ?? RecordVoiceRecorderEngine(),
        localSourceAdapter = localAdapter ?? LocalAudioSourceAdapter(),
        libraryStore = libraryStore ?? LocalLibraryStore(),
        artworkCache = artworkCache ?? ArtworkCacheManager.instance {
    subsonicSourceAdapter =
        subsonicAdapter ?? SubsonicSourceAdapter(store: this.libraryStore);
    this.spotifyAdapter =
        spotifyAdapter ?? SpotifySourceAdapter(store: this.libraryStore);
    this.appleMusicAdapter =
        appleMusicAdapter ?? AppleMusicSourceAdapter(store: this.libraryStore);
    this.internetArchiveAdapter =
        internetArchiveAdapter ?? InternetArchiveSourceAdapter();
    this.jamendoAdapter =
        jamendoAdapter ?? JamendoSourceAdapter(store: this.libraryStore);
    this.soundCloudAdapter =
        soundCloudAdapter ?? SoundCloudSourceAdapter(store: this.libraryStore);
    this.neteaseAdapter = neteaseAdapter ??
        RelaySourceAdapter(
          sourceType: AudioSourceType.netease,
          store: this.libraryStore,
        );
    this.qqMusicAdapter = qqMusicAdapter ??
        RelaySourceAdapter(
          sourceType: AudioSourceType.qqMusic,
          store: this.libraryStore,
        );
    musicScanner = LocalMusicScanner(store: this.libraryStore);
    final relayAdapters = <AudioSourceType, AudioSourceAdapter>{
      AudioSourceType.netease: this.neteaseAdapter,
      AudioSourceType.qqMusic: this.qqMusicAdapter,
    };
    _adapters = adapters != null
        ? {...relayAdapters, ...adapters}
        : {
            ...createDefaultSourceAdapters(
              localAdapter: localSourceAdapter,
              subsonicAdapter: subsonicSourceAdapter,
              spotifyAdapter: this.spotifyAdapter,
              appleMusicAdapter: this.appleMusicAdapter,
              internetArchiveAdapter: this.internetArchiveAdapter,
              jamendoAdapter: this.jamendoAdapter,
              soundCloudAdapter: this.soundCloudAdapter,
              store: this.libraryStore,
            ),
            ...relayAdapters,
          };
    _bindStreams();
    ready = _bootstrapCatalogsSync(autoPlayOnBoot: autoPlayOnBoot);
  }

  void _bindStreams() {
    final engine = playerEngine;
    if (engine is JustAudioPlayerEngine) {
      final cb = engine.mediaCallbacks;
      cb.onPlay = () async {
        if (!isPlaying) await togglePlayPause();
      };
      cb.onPause = () async {
        if (isPlaying) await togglePlayPause();
      };
      cb.onSkipToNext = () => nextTrack();
      cb.onSkipToPrevious = () => prevTrack();
      cb.onSeek = (pos) => seekToPosition(pos);
      cb.onSetSpeed = (spd) => setPlaybackSpeed(spd);
    }

    _inputSub = inputBus.stream.listen(_handleInput);
    _memoAmpSub = voiceRecorder.amplitudeStream.listen((amp) {
      if (!_isRecordingMemo) return;
      _allRecordedPeaks.add(amp);
      _liveRecordingPeaks.add(amp);
      if (_liveRecordingPeaks.length > 24) {
        _liveRecordingPeaks.removeAt(0);
      }
      notifyListeners();
    });
    _posSub = playerEngine.positionStream.listen((pos) {
      if (_playingMemoId != null) {
        _memoPlaybackPosition = pos;
        notifyListeners();
        return;
      }
      final cur = playbackState;
      _playbackBySource[_activeSource] = cur.copyWith(position: pos);
      // 播放过程中每 3 秒节流落盘当前断点，防止上滑杀掉 App 未手动暂停时丢失播放进度
      if (cur.isPlaying && pos.inSeconds > 0) {
        final now = DateTime.now();
        if (now.difference(_lastSessionPersistAt) >= const Duration(seconds: 3)) {
          _lastSessionPersistAt = now;
          unawaited(persistSourceSession(_activeSource));
        }
      }
      notifyListeners();
    });
    _durSub = playerEngine.durationStream.listen((dur) {
      if (dur == null || dur.inMilliseconds <= 0 || _playingMemoId != null) {
        return;
      }
      final cur = playbackState;
      _playbackBySource[_activeSource] = cur.copyWith(duration: dur);
      notifyListeners();
    });
    _playingSub = playerEngine.playingStream.listen((playing) {
      if (_playingMemoId != null) {
        notifyListeners();
        return;
      }
      final cur = playbackState;
      if (cur.isPlaying != playing) {
        _playbackBySource[_activeSource] = cur.copyWith(isPlaying: playing);
        notifyListeners();
      }
    });
    _completedSub = playerEngine.completedStream.listen((_) {
      if (_playingMemoId != null) {
        _playingMemoId = null;
        _memoPlaybackPosition = Duration.zero;
        _restoreMusicTrackAfterMemo();
        notifyListeners();
        return;
      }
      _onTrackCompleted();
    });

    for (final entry in _adapters.entries) {
      final external = entry.value.externalPlayback;
      if (external == null) continue;
      final source = entry.key;
      _externalPlaybackSubs.add(
        external.playbackStateStream.listen((snapshot) {
          if (_playingMemoId != null || _activeSource != source) return;
          if (!external.isExternalPlaybackReady) return;
          final cur = playbackStateFor(source);
          var nextIdx = cur.currentIndex;
          if (snapshot.trackId != null && snapshot.trackId!.isNotEmpty) {
            final found =
                cur.queue.indexWhere((t) => t.id == snapshot.trackId);
            if (found >= 0) {
              nextIdx = found;
            }
          }
          _playbackBySource[source] = cur.copyWith(
            currentIndex: nextIdx,
            isPlaying: snapshot.isPlaying,
            position: snapshot.position,
            duration: snapshot.duration ?? cur.duration,
            errorMessage: snapshot.errorMessage,
          );
          if (snapshot.errorMessage != null &&
              snapshot.errorMessage!.isNotEmpty) {
            _capabilityNotice = snapshot.errorMessage;
          }
          notifyListeners();
        }),
      );
    }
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
      await motionArtworkManager.restoreFromStore(libraryStore);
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

      final cachedMemos = await libraryStore.loadVoiceMemos();
      if (cachedMemos.isNotEmpty) {
        final existingIds = _memos.map((m) => m.id).toSet();
        final fresh = [
          ...cachedMemos,
          for (final demo in _memos)
            if (!existingIds.contains(demo.id) ||
                !cachedMemos.any((c) => c.id == demo.id))
              demo,
        ];
        _memos
          ..clear()
          ..addAll(fresh);
      }

      await subsonicSourceAdapter.restorePersistedState();
      await spotifyAdapter.restorePersistedState();
      await appleMusicAdapter.restorePersistedState();
      await jamendoAdapter.restorePersistedState();
      await soundCloudAdapter.restorePersistedState();
      await neteaseAdapter.restorePersistedState();
      await qqMusicAdapter.restorePersistedState();
      await reloadSourceCatalog(AudioSourceType.subsonic, notify: false);
      await reloadSourceCatalog(AudioSourceType.spotify, notify: false);
      await reloadSourceCatalog(AudioSourceType.appleMusic, notify: false);
      await reloadSourceCatalog(AudioSourceType.netease, notify: false);
      await reloadSourceCatalog(AudioSourceType.qqMusic, notify: false);
      await _restoreUiSettings();
      await _restorePersistedFavorites();
      await _restorePersistedSourceSessions();
    } catch (_) {
      // 忽略无权限环境，回退内置演示曲库
    }

    final initialState = playbackState;
    if (activeCapabilities.supportsPlaybackSpeed && initialState.speed != 1.0) {
      await playerEngine.setSpeed(initialState.speed);
    }
    final track = initialState.currentTrack;
    if (track != null) {
      final playable = await _resolveRelayTrackIfNeeded(track);
      if (playable != null) {
        await playerEngine.loadTrack(
          playable,
          initialPosition: initialState.position,
          autoPlay: autoPlayOnBoot,
        );
        _engineLoadedTrackKey = '${_activeSource.name}:${track.id}';
      }
    }
    notifyListeners();
  }

  /// App 进入后台 / 即将被系统回收时立刻冲刷当前音源断点与外观设置
  Future<void> flushPersistence() async {
    await _persistUiSettings();
    await persistSourceSession(_activeSource);
  }

  bool get isScanningLocal => _isScanningLocal;
  bool get isDownloadingOffline => _isDownloadingOffline;
  String? get lastScanMessage => _lastScanMessage;
  String? get capabilityNotice => _capabilityNotice;
  WheelTextInputSession? get wheelInputSession => _wheelInputSession;

  ExternalPlaybackBackend? get _activeExternalBackend {
    if (_playingMemoId != null) return null;
    final backend = activeAdapter.externalPlayback;
    if (backend != null && backend.isExternalPlaybackReady) {
      return backend;
    }
    return null;
  }

  void showCapabilityNotice(String message) {
    _capabilityNotice = message;
    _lastScanMessage = message;
    notifyListeners();
  }

  void clearCapabilityNotice() {
    if (_capabilityNotice == null) return;
    _capabilityNotice = null;
    notifyListeners();
  }

  static const String _uiSettingsKey = 'ui_preferences_v1';

  static String _sessionStorageKey(AudioSourceType source) =>
      'source_playback_session_${source.name}_v1';

  static String _favoritesStorageKey(AudioSourceType source) =>
      'source_favorites_${source.name}_v1';

  Future<void> _persistUiSettings() async {
    try {
      final payload = jsonEncode({
        'skinId': skinController.current.id,
        'followSystemAppearance': skinController.followSystemAppearance,
        'hardwareFullScreenMode': skinController.hardwareFullScreenMode,
        'activeSource': _activeSource.name,
      });
      await libraryStore.saveSetting(_uiSettingsKey, payload);
    } catch (_) {}
  }

  Future<void> _restoreUiSettings() async {
    try {
      final raw = await libraryStore.loadSetting(_uiSettingsKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final savedSkinId = map['skinId'] as String?;
      if (savedSkinId != null && savedSkinId.isNotEmpty) {
        skinController.selectSkinById(savedSkinId);
      }
      final followSys = map['followSystemAppearance'];
      if (followSys is bool) {
        skinController.setFollowSystemAppearance(followSys);
      }
      final hw = map['hardwareFullScreenMode'];
      if (hw is bool) {
        skinController.setHardwareMode(hw);
      }
      final savedSource = map['activeSource'] as String?;
      if (savedSource != null && savedSource.isNotEmpty) {
        for (final candidate in AudioSourceType.values) {
          if (candidate.name == savedSource) {
            _activeSource = candidate;
            break;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _persistSourceFavorites(AudioSourceType source) async {
    try {
      final ids = (_favoritesBySource[source] ?? const <String>{}).toList();
      await libraryStore.saveSetting(_favoritesStorageKey(source), jsonEncode(ids));
    } catch (_) {}
  }

  Future<void> _restorePersistedFavorites() async {
    for (final src in AudioSourceType.values) {
      if (src == AudioSourceType.local) continue;
      try {
        final raw = await libraryStore.loadSetting(_favoritesStorageKey(src));
        if (raw == null || raw.isEmpty) continue;
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;
        final favs = decoded.map((e) => e.toString()).toSet();
        if (favs.isEmpty) continue;
        _favoritesBySource[src] = favs;
        final albums = _albumsBySource[src] ?? const [];
        if (albums.isNotEmpty) {
          _albumsBySource[src] = albums
              .map(
                (a) => a.copyWith(
                  tracks: a.tracks
                      .map((t) => t.copyWith(isFavorite: favs.contains(t.id)))
                      .toList(growable: false),
                ),
              )
              .toList(growable: false);
        }
        final state = _playbackBySource[src];
        if (state != null && state.queue.isNotEmpty) {
          _playbackBySource[src] = state.copyWith(
            queue: state.queue
                .map((t) => t.copyWith(isFavorite: favs.contains(t.id)))
                .toList(growable: false),
          );
        }
      } catch (_) {}
    }
  }

  /// 持久化指定音源的独立播放队列顺序、当前曲目、循环模式、倍速与精准断点进度
  Future<void> persistSourceSession(AudioSourceType source) async {
    try {
      final state = playbackStateFor(source);
      final current = state.currentTrack;
      final queueIds = state.queue
          .take(200)
          .map((t) => t.id)
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      final payload = jsonEncode({
        if (current != null) 'trackId': current.id,
        if (queueIds.isNotEmpty) 'queueTrackIds': queueIds,
        'positionMs': state.position.inMilliseconds,
        'speed': state.speed,
        'repeatMode': state.repeatMode.name,
      });
      await libraryStore.saveSetting(_sessionStorageKey(source), payload);
    } catch (_) {}
  }

  Future<void> _restorePersistedSourceSessions() async {
    for (final src in AudioSourceType.values) {
      final raw = await libraryStore.loadSetting(_sessionStorageKey(src));
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final savedTrackId = map['trackId'] as String?;
        final savedQueueRaw = map['queueTrackIds'];
        final posMs = math.max(0, (map['positionMs'] as num?)?.toInt() ?? 0);
        final savedSpeed = ((map['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.1, 2.0);
        final repeatRaw = map['repeatMode'] as String?;
        final curState = playbackStateFor(src);

        RepeatMode mode = curState.repeatMode;
        for (final candidate in RepeatMode.values) {
          if (candidate.name == repeatRaw) {
            mode = candidate;
            break;
          }
        }
        if (curState.queue.isEmpty) {
          _playbackBySource[src] = curState.copyWith(
            speed: savedSpeed,
            repeatMode: mode,
          );
          continue;
        }

        // 若持久化了上次播放队列顺序，优先还原原歌单/专辑队列，避免重进后重置为全曲库首曲
        var restoredQueue = curState.queue;
        if (savedQueueRaw is List && savedQueueRaw.isNotEmpty) {
          final byId = {for (final t in curState.queue) t.id: t};
          final matched = <TrackModel>[];
          for (final id in savedQueueRaw) {
            final t = byId[id.toString()];
            if (t != null) matched.add(t);
          }
          if (matched.isNotEmpty) {
            restoredQueue = List<TrackModel>.unmodifiable(matched);
          }
        }

        var targetIdx = curState.currentIndex.clamp(0, restoredQueue.length - 1);
        if (savedTrackId != null) {
          final foundIdx = restoredQueue.indexWhere((t) => t.id == savedTrackId);
          if (foundIdx >= 0) {
            targetIdx = foundIdx;
          }
        }
        final targetTrack = restoredQueue[targetIdx];
        final durMs = targetTrack.duration.inMilliseconds;
        final safePos = Duration(
          milliseconds: durMs > 0 ? posMs.clamp(0, durMs) : posMs,
        );
        _playbackBySource[src] = curState.copyWith(
          queue: restoredQueue,
          currentIndex: targetIdx,
          position: safePos,
          duration: targetTrack.duration,
          speed: savedSpeed,
          repeatMode: mode,
        );
      } catch (_) {}
    }
  }

  /// 打开屏内经典 iPod 转盘字符选择器 + 系统键盘弹窗双模输入页
  void openWheelTextInput({
    required String title,
    required String hint,
    String initialValue = '',
    bool obscureText = false,
    bool isUrlField = false,
    bool preferNativeKeyboard = false,
    required Future<void> Function(String value) onSubmitted,
  }) {
    final session = WheelTextInputSession(
      title: title,
      hint: hint,
      initialValue: initialValue,
      obscureText: obscureText,
      isUrlField: isUrlField,
      onSubmitted: onSubmitted,
    );
    if (preferNativeKeyboard) session.requestNativeDialog = true;
    _wheelInputSession = session;
    _push(PodPageType.wheelTextInput, title);
  }

  void acknowledgeNativeInputDialogRequest() {
    final session = _wheelInputSession;
    if (session != null && session.requestNativeDialog) {
      session.requestNativeDialog = false;
    }
  }

  /// 调起原生输入框弹窗（桌面/移动端点击输入框或辅助快捷触发）
  void triggerNativeKeyboardForActiveInput() {
    final session = _wheelInputSession;
    if (session == null) return;
    session.requestNativeDialog = true;
    notifyListeners();
  }

  /// 提交原生键盘弹窗文本并完成当前双模输入会话
  Future<void> submitNativeWheelTextInput(String newValue) async {
    final session = _wheelInputSession;
    if (session == null) return;
    session.text = newValue;
    session.requestNativeDialog = false;
    await _commitWheelTextInput();
  }

  Future<void> _commitWheelTextInput() async {
    final session = _wheelInputSession;
    if (session == null) return;
    final finalValue = session.text.trim();
    _wheelInputSession = null;
    if (currentPage == PodPageType.wheelTextInput && _stack.length > 1) {
      _lastTransitionIsPush = false;
      _stack.removeLast();
    }
    await session.onSubmitted(finalValue);
    notifyListeners();
  }

  /// 配置并保存 Subsonic / Navidrome 服务器凭证（密码立即转加盐 MD5 Token，不落盘明文）
  Future<void> configureSubsonicCredentials({
    String? serverUrl,
    String? username,
    String? password,
    String? customSalt,
  }) async {
    final cur = subsonicSourceAdapter.config;
    SubsonicConfig updated;
    if (password != null && password.isNotEmpty) {
      updated = SubsonicConfig.fromPassword(
        serverUrl: serverUrl ?? cur.serverUrl,
        username: username ?? cur.username,
        password: password,
        customSalt: customSalt,
      );
    } else {
      updated = cur.copyWith(
        serverUrl: serverUrl ?? cur.serverUrl,
        username: username ?? cur.username,
      );
    }
    await subsonicSourceAdapter.updateConfig(updated, persist: true);
    _lastScanMessage = updated.isConfigured
        ? '已保存 Navidrome 加盐认证凭证'
        : '已更新服务器参数，请继续完善账号与密码';
    notifyListeners();
  }

  /// 测试 Subsonic 服务器连通性与 OpenSubsonic 扩展能力
  Future<SubsonicPingResult> testSubsonicConnection() async {
    _lastScanMessage = '正在连接 Navidrome / Subsonic...';
    notifyListeners();
    final res = await subsonicSourceAdapter.testConnection();
    _lastScanMessage = res.message;
    notifyListeners();
    return res;
  }

  /// 同步或检索 Subsonic 远程曲库（首屏分页）
  Future<SubsonicPingResult> syncSubsonicLibrary({String query = ''}) async {
    _lastScanMessage = query.trim().isEmpty
        ? '正在同步远程曲库...'
        : '正在检索 "$query"...';
    notifyListeners();
    final res = await subsonicSourceAdapter.syncRemoteCatalog(query: query);
    if (res.ok) {
      _playbackBySource.remove(AudioSourceType.subsonic);
      await reloadSourceCatalog(AudioSourceType.subsonic, notify: false);
    }
    _lastScanMessage = res.message;
    notifyListeners();
    return res;
  }

  /// 分页加载下一页 Subsonic 专辑与曲目
  Future<int> loadMoreSubsonicPage() async {
    _lastScanMessage = '正在加载下一页曲库...';
    notifyListeners();
    final count = await subsonicSourceAdapter.loadNextPage();
    await reloadSourceCatalog(AudioSourceType.subsonic, notify: false);
    _lastScanMessage = count > 0
        ? '已追加加载 $count 首曲目'
        : '已到达曲库末尾';
    notifyListeners();
    return count;
  }

  /// 下载指定或当前播放的 Subsonic 曲目到本地离线缓存
  Future<TrackModel?> downloadTrackForOffline(TrackModel track) async {
    if (_isDownloadingOffline) return null;
    if (track.sourceType != AudioSourceType.subsonic) return null;
    _isDownloadingOffline = true;
    _lastScanMessage = '正在缓存离线无损音频：${track.title}...';
    notifyListeners();
    try {
      final cachedTrack = await subsonicSourceAdapter.downloadTrackOffline(track);
      await reloadSourceCatalog(AudioSourceType.subsonic, notify: false);
      _lastScanMessage =
          '已离线缓存：${track.title} (${subsonicSourceAdapter.offlineCache.formattedSize})';
      return cachedTrack;
    } catch (e) {
      _lastScanMessage = '离线缓存失败: $e';
      return null;
    } finally {
      _isDownloadingOffline = false;
      notifyListeners();
    }
  }

  /// 清空 Subsonic 离线音频下载缓存
  Future<void> clearSubsonicOfflineCache() async {
    await subsonicSourceAdapter.clearOfflineCache();
    await reloadSourceCatalog(AudioSourceType.subsonic, notify: false);
    _lastScanMessage = '已清空 Subsonic 离线音频缓存';
    notifyListeners();
  }

  /// 检索并同步 Internet Archive 公开音频档案
  Future<String> syncInternetArchiveCatalog({String query = ''}) async {
    _lastScanMessage = query.trim().isEmpty
        ? '正在检索 Internet Archive 公开档案...'
        : '正在检索 Archive "$query"...';
    notifyListeners();
    final msg = await internetArchiveAdapter.searchAndSync(query: query);
    if (internetArchiveAdapter.hasRemoteCatalog) {
      _playbackBySource.remove(AudioSourceType.internetArchive);
      await reloadSourceCatalog(AudioSourceType.internetArchive, notify: false);
    }
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 配置 Jamendo Client ID
  Future<void> configureJamendoClientId(String clientId) async {
    await jamendoAdapter.updateClientId(clientId, persist: true);
    _lastScanMessage = jamendoAdapter.isConfigured
        ? '已保存 Jamendo Client ID'
        : '已清空 Jamendo Client ID';
    notifyListeners();
  }

  /// 同步 Jamendo 独立曲库与在线电台流
  Future<String> syncJamendoCatalog({String query = ''}) async {
    _lastScanMessage = '正在拉取 Jamendo 曲库与电台流...';
    notifyListeners();
    final msg = await jamendoAdapter.syncCatalogAndRadios(query: query);
    if (jamendoAdapter.hasRemoteCatalog) {
      _playbackBySource.remove(AudioSourceType.jamendo);
      await reloadSourceCatalog(AudioSourceType.jamendo, notify: false);
    }
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 配置 SoundCloud Client ID
  Future<void> configureSoundCloudClientId(String clientId) async {
    await soundCloudAdapter.updateClientId(clientId, persist: true);
    _lastScanMessage = soundCloudAdapter.isConfigured
        ? '已保存 SoundCloud Client ID'
        : '已清空 SoundCloud Client ID';
    notifyListeners();
  }

  /// 发起 Apple Music 原生授权（iOS MusicKit / Android MusicKit App 授权）
  Future<String> authorizeAppleMusic() async {
    _lastScanMessage = '正在连接 Apple Music 授权...';
    notifyListeners();
    final msg = await appleMusicAdapter.authorize();
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 配置 Apple Music Developer Token (Android / REST API 所需)
  Future<void> configureAppleMusicDeveloperToken(String token) async {
    await appleMusicAdapter.updateDeveloperToken(token, persist: true);
    _lastScanMessage = appleMusicAdapter.hasDeveloperToken
        ? '已保存 Apple Developer Token'
        : '已清空 Apple Developer Token';
    notifyListeners();
  }

  /// 同步 Apple Music 资料库歌单、专辑与单曲
  Future<String> syncAppleMusicLibrary() async {
    _lastScanMessage = '正在同步 Apple Music 资料库...';
    notifyListeners();
    final msg = await appleMusicAdapter.syncLibrary();
    if (appleMusicAdapter.hasRemoteCatalog) {
      _playbackBySource.remove(AudioSourceType.appleMusic);
      await reloadSourceCatalog(AudioSourceType.appleMusic, notify: false);
    }
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 退出并清除 Apple Music 本地会话令牌
  Future<void> clearAppleMusicSession() async {
    await appleMusicAdapter.clearSession();
    _playbackBySource.remove(AudioSourceType.appleMusic);
    await reloadSourceCatalog(AudioSourceType.appleMusic, notify: false);
    _lastScanMessage = appleMusicAdapter.lastStatusMessage;
    notifyListeners();
  }

  /// 配置 Spotify Client ID 与 Redirect URI
  Future<void> configureSpotifyCredentials({
    String? clientId,
    String? redirectUri,
  }) async {
    await spotifyAdapter.updateCredentials(
      clientId: clientId,
      redirectUri: redirectUri,
      persist: true,
    );
    _lastScanMessage = spotifyAdapter.isConfigured
        ? '已保存 Spotify OAuth 配置'
        : '已清空 Spotify Client ID';
    notifyListeners();
  }

  /// 发起 Spotify OAuth 2.0 (PKCE) 授权登录
  Future<String> authorizeSpotifyWithPkce() async {
    _lastScanMessage = '正在拉起 Spotify OAuth 2.0 (PKCE) 授权...';
    notifyListeners();
    final msg = await spotifyAdapter.authorizeWithPkce();
    _lastScanMessage = msg;
    if (spotifyAdapter.isNonPremiumAccount) {
      _capabilityNotice = spotifyAdapter.degradedFeatureHint('not_premium');
    }
    notifyListeners();
    return msg;
  }

  /// 使用手动粘贴的 OAuth 回调链接完成 PKCE 登录
  Future<String> completeSpotifyPkceCallback(String callbackUrl) async {
    _lastScanMessage = '正在验证 Spotify 授权回调并换取令牌...';
    notifyListeners();
    final msg = await spotifyAdapter.completePkceCallback(callbackUrl);
    _lastScanMessage = msg;
    if (spotifyAdapter.isNonPremiumAccount) {
      _capabilityNotice = spotifyAdapter.degradedFeatureHint('not_premium');
    }
    notifyListeners();
    return msg;
  }

  /// 连接本机 SpotifyAppRemote SDK
  Future<String> connectSpotifyAppRemote() async {
    _lastScanMessage = '正在连接本机 SpotifyAppRemote...';
    notifyListeners();
    final msg = await spotifyAdapter.connectAppRemote();
    _lastScanMessage = msg;
    if (!spotifyAdapter.remoteStatus.isConnected) {
      _capabilityNotice = msg;
    } else {
      _capabilityNotice = null;
    }
    notifyListeners();
    return msg;
  }

  /// 同步 Spotify 个人歌单、收藏曲目与专辑（自动刷新过期登录态）
  Future<String> syncSpotifyLibrary() async {
    _lastScanMessage = '正在同步 Spotify 歌单、收藏与专辑...';
    notifyListeners();
    final msg = await spotifyAdapter.syncLibrary();
    if (spotifyAdapter.hasRemoteCatalog) {
      _playbackBySource.remove(AudioSourceType.spotify);
      await reloadSourceCatalog(AudioSourceType.spotify, notify: false);
    }
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 退出 Spotify 登录态并清除本地 Token
  Future<void> logoutSpotify() async {
    await spotifyAdapter.logout();
    _playbackBySource.remove(AudioSourceType.spotify);
    await reloadSourceCatalog(AudioSourceType.spotify, notify: false);
    _lastScanMessage = spotifyAdapter.lastStatusMessage;
    _capabilityNotice = null;
    notifyListeners();
  }

  /// 同步 SoundCloud 公开音频流曲库
  Future<String> syncSoundCloudCatalog({String query = ''}) async {
    _lastScanMessage = '正在检索 SoundCloud 公开音频流...';
    notifyListeners();
    final msg = await soundCloudAdapter.syncPublicTracks(query: query);
    if (soundCloudAdapter.hasRemoteCatalog) {
      _playbackBySource.remove(AudioSourceType.soundcloud);
      await reloadSourceCatalog(AudioSourceType.soundcloud, notify: false);
    }
    _lastScanMessage = msg;
    notifyListeners();
    return msg;
  }

  /// 当前正在配置的开放曲库目标（供右侧预览面板读取）
  AudioSourceType? get previewedOpenSource {
    if (currentPage == PodPageType.openSourceSettings) {
      final ctx = _stack.last.contextData;
      if (ctx is AudioSourceType) return ctx;
    }
    return null;
  }

  Future<void> _hydrateLyricsIfNeeded(TrackModel track) async {
    try {
      String? lrc;
      if (track.sourceType == AudioSourceType.subsonic) {
        if (!subsonicSourceAdapter.config.isConfigured) return;
        lrc = await subsonicSourceAdapter.fetchAndCacheLyrics(track);
      } else if (track.sourceType == AudioSourceType.netease ||
          track.sourceType == AudioSourceType.qqMusic) {
        lrc = await _relayAdapterFor(track.sourceType).fetchLyrics(track);
      } else {
        return;
      }
      if (lrc == null || lrc.isEmpty || lrc == track.lyrics) return;

      final source = track.sourceType;
      final albums = _albumsBySource[source];
      if (albums != null) {
        _albumsBySource[source] = albums
            .map(
              (a) => a.copyWith(
                tracks: a.tracks
                    .map((t) => t.id == track.id ? t.copyWith(lyrics: lrc) : t)
                    .toList(growable: false),
              ),
            )
            .toList(growable: false);
      }

      final state = _playbackBySource[source];
      if (state != null) {
        _playbackBySource[source] = state.copyWith(
          queue: state.queue
              .map((t) => t.id == track.id ? t.copyWith(lyrics: lrc) : t)
              .toList(growable: false),
        );
      }
      notifyListeners();
    } catch (_) {}
  }

  /// 自托管中继音源辅助方法（网易云 / QQ 音乐共用，严格按音源隔离状态）
  RelaySourceAdapter _relayAdapterFor(AudioSourceType source) =>
      source == AudioSourceType.qqMusic ? qqMusicAdapter : neteaseAdapter;

  /// 当前正在配置的中继音源（供设置页右侧预览读取）
  AudioSourceType get previewedRelaySource {
    if (currentPage == PodPageType.relaySettings) {
      final ctx = _stack.last.contextData;
      if (ctx is AudioSourceType) return ctx;
    }
    return AudioSourceType.netease;
  }

  Future<void> configureRelayBaseUrl(
    AudioSourceType source,
    String raw,
  ) async {
    final adapter = _relayAdapterFor(source);
    try {
      await adapter.authClient.configureBaseUrl(raw);
      showCapabilityNotice(
        '${source.label} 连接模式已设为 ${adapter.authClient.connectionLabel}',
      );
    } catch (e) {
      showCapabilityNotice(e.toString());
    }
    notifyListeners();
  }

  /// 发送网易云短信验证码
  Future<bool> relaySendSmsCaptcha(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'\D'), '');
    if (cleaned.isEmpty) {
      showCapabilityNotice('请输入 11 位中国大陆手机号');
      notifyListeners();
      return false;
    }
    showCapabilityNotice('正在发送网易云短信验证码…');
    notifyListeners();
    try {
      await neteaseAdapter.authClient.sendSmsCaptcha(cleaned);
      showCapabilityNotice('验证码已发送至 $cleaned，请查收短信');
      notifyListeners();
      return true;
    } catch (e) {
      showCapabilityNotice('发送验证码失败：$e');
      notifyListeners();
      return false;
    }
  }

  /// 网易云手机号 + 验证码登录，成功后自动同步个人曲库
  Future<void> relayLoginBySms(String phone, String captcha) async {
    showCapabilityNotice('正在验证网易云短信验证码…');
    notifyListeners();
    try {
      await neteaseAdapter.authClient.loginBySms(phone, captcha);
      showCapabilityNotice(
        '网易云登录成功（${neteaseAdapter.authClient.session.displayName}），正在同步个人歌单…',
      );
      notifyListeners();
      await syncRelayLibrary(AudioSourceType.netease);
      if (neteaseAdapter.hasRemoteCatalog) {
        await switchSource(AudioSourceType.netease);
      }
    } catch (e) {
      showCapabilityNotice('网易云登录失败：$e');
    }
    notifyListeners();
  }

  /// 网易云手机号 + 密码登录，成功后自动同步个人曲库
  Future<void> relayLoginByPassword(String phone, String password) async {
    showCapabilityNotice('正在使用手机号与密码登录网易云…');
    notifyListeners();
    try {
      await neteaseAdapter.authClient.loginByPassword(phone, password);
      showCapabilityNotice(
        '网易云登录成功（${neteaseAdapter.authClient.session.displayName}），正在同步个人歌单…',
      );
      notifyListeners();
      await syncRelayLibrary(AudioSourceType.netease);
      if (neteaseAdapter.hasRemoteCatalog) {
        await switchSource(AudioSourceType.netease);
      }
    } catch (e) {
      showCapabilityNotice('网易云登录失败：$e');
    }
    notifyListeners();
  }

  /// 导入浏览器登录后的 Cookie（或裸 MUSIC_U 值）并校验登录态，成功后自动同步并切换音源
  Future<void> relayLoginByCookie(
    AudioSourceType source,
    String cookie,
  ) async {
    final adapter = _relayAdapterFor(source);
    showCapabilityNotice('正在校验 ${source.label} 登录凭证…');
    notifyListeners();
    try {
      await adapter.authClient.loginByCookie(cookie);
      showCapabilityNotice(
        '${source.label} 登录成功（${adapter.authClient.session.displayName}），正在同步歌单…',
      );
      notifyListeners();
      await syncRelayLibrary(source);
      if (adapter.hasRemoteCatalog) {
        await switchSource(source);
      }
    } catch (e) {
      showCapabilityNotice('${source.label} 登录失败：$e');
    }
    notifyListeners();
  }

  /// 同步指定中继音源的个人歌单、专辑与曲目（不影响其它音源）
  Future<void> syncRelayLibrary(AudioSourceType source) async {
    final adapter = _relayAdapterFor(source);
    final ok = await adapter.syncLibrary();
    if (ok) {
      _playbackBySource.remove(source);
      await reloadSourceCatalog(source, notify: false);
      showCapabilityNotice(
        '${source.label} 已同步 ${adapter.authClient.session.displayName}：'
        '${_playlistsBySource[source]?.length ?? 0} 个歌单 / '
        '${_albumsBySource[source]?.length ?? 0} 张专辑',
      );
    } else {
      showCapabilityNotice(
        '${source.label} 同步失败：${adapter.syncError ?? '未知错误'}',
      );
    }
    notifyListeners();
  }

  Future<void> checkRelayStatus(AudioSourceType source) async {
    final adapter = _relayAdapterFor(source);
    final ok = await adapter.authClient.checkStatus();
    showCapabilityNotice(
      ok
          ? '${source.label} 登录态有效：${adapter.authClient.session.displayName}'
          : '${source.label} 登录态已失效：${adapter.authClient.lastError ?? '请重新登录'}',
    );
    notifyListeners();
  }

  Future<void> clearRelaySession(AudioSourceType source) async {
    final adapter = _relayAdapterFor(source);
    await adapter.authClient.clearSession();
    adapter.clearCatalog();
    _playbackBySource.remove(source);
    _favoritesBySource.remove(source);
    await reloadSourceCatalog(source, notify: false);
    showCapabilityNotice('已清除 ${source.label} 本地登录会话');
    notifyListeners();
  }

  /// 播放前换取有时效的上游播放链接（凭据仅经 X-Relay-Cookie 头传输）
  Future<TrackModel?> _resolveRelayTrackIfNeeded(TrackModel track) async {
    if (track.sourceType != AudioSourceType.netease &&
        track.sourceType != AudioSourceType.qqMusic) {
      return track;
    }
    final adapter = _relayAdapterFor(track.sourceType);
    final resolved = await adapter.resolvePlayableTrack(track);
    if (resolved == null) {
      showCapabilityNotice(
        '${track.sourceType.label} 暂无法播放：'
        '${adapter.lastPlaybackError ?? '无法获取播放地址'}',
      );
      return null;
    }
    return resolved;
  }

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

  /// 为当前播放专辑导入自定义动态封面（支持 `.mp4` / `.webm` / `.mov` / `.gif` / `.webp`）
  Future<void> bindCurrentAlbumMotionArtwork() async {
    final album = playingAlbum;
    final msg = await motionArtworkManager.pickAndBindForAlbum(album);
    if (msg != null && msg.isNotEmpty) {
      showCapabilityNotice(msg);
    }
    notifyListeners();
  }

  /// 清除当前播放专辑的自定义动态封面绑定（恢复官方/伴生/智能活封面）
  Future<void> clearCurrentAlbumMotionArtwork() async {
    final album = playingAlbum;
    await motionArtworkManager.clearAlbum(
      sourceType: album.sourceType,
      albumId: album.id,
    );
    showCapabilityNotice('已移除《${album.title}》的自定义动态封面');
    notifyListeners();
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
  String? get parentTitle =>
      _stack.length >= 2 ? _stack[_stack.length - 2].title : null;
  List<String> get breadcrumbTitles =>
      _stack.map((f) => f.title).toList(growable: false);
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
  NowPlayingOverlayMode get nowPlayingOverlay => _nowPlayingOverlay;
  bool get showLyrics => _nowPlayingOverlay == NowPlayingOverlayMode.lyrics;
  bool get showNowPlayingControls =>
      _nowPlayingOverlay == NowPlayingOverlayMode.controls;
  int get nowPlayingControlIndex => _nowPlayingControlIndex;
  bool get isNowPlayingSpeedScrubLocked => _nowPlayingSpeedScrubLocked;
  bool get isFullScreenDynamicCover => _isFullScreenDynamicCover;

  /// 切换正在播放页「全屏动态封面」模式（收起下半屏虚拟转盘，铺满全屏动态封面 + 液态玻璃播放胶囊）
  void toggleFullScreenDynamicCover() {
    _isFullScreenDynamicCover = !_isFullScreenDynamicCover;
    if (_isFullScreenDynamicCover) {
      _nowPlayingOverlay = NowPlayingOverlayMode.none;
      _nowPlayingSpeedScrubLocked = false;
    }
    notifyListeners();
  }

  /// 显式设置「全屏动态封面」模式开关
  void setFullScreenDynamicCover(bool enabled) {
    if (_isFullScreenDynamicCover == enabled) return;
    _isFullScreenDynamicCover = enabled;
    if (enabled) {
      _nowPlayingOverlay = NowPlayingOverlayMode.none;
      _nowPlayingSpeedScrubLocked = false;
    }
    notifyListeners();
  }
  SleepTimerPreset get sleepPreset => _sleepPreset;
  Duration? get sleepTimerRemaining => playbackState.sleepTimerRemaining;
  bool get stopAfterCurrentTrack => playbackState.stopAfterCurrentTrack;

  String get sleepTimerLabel {
    if (playbackState.stopAfterCurrentTrack) return '本曲结束';
    final rem = playbackState.sleepTimerRemaining;
    if (rem != null && rem.inSeconds > 0) return _formatDuration(rem);
    return '关闭';
  }

  bool get isRecordingMemo => _isRecordingMemo;
  bool get memoPreferWav => _memoPreferWav;
  String get memoRecordingFormat => _memoPreferWav ? 'WAV' : 'M4A';
  int get recordingSeconds => _recordingSeconds;
  List<double> get liveRecordingPeaks => List.unmodifiable(_liveRecordingPeaks);
  String? get playingMemoId => _playingMemoId;
  Duration get memoPlaybackPosition => _memoPlaybackPosition;

  /// 当前菜单聚焦或详情页打开的语音备忘录（供右侧动态波形预览窗展示）
  VoiceMemoModel? get previewedMemo {
    if (currentPage == PodPageType.voiceMemoDetail) {
      final id = _stack.last.contextData as String?;
      for (final m in _memos) {
        if (m.id == id) return m;
      }
    }
    if (currentPage == PodPageType.voiceMemos) {
      // 前 2 项为「开始录音」与「录音格式」，索引 >= 2 对应具体备忘录
      final memoIdx = selectedIndex - 2;
      if (memoIdx >= 0 && memoIdx < _memos.length) {
        return _memos[memoIdx];
      }
    }
    if (_playingMemoId != null) {
      for (final m in _memos) {
        if (m.id == _playingMemoId) return m;
      }
    }
    return null;
  }

  double get progress => playbackState.progress;
  Duration get position => playbackState.position;
  Duration get duration => playbackState.effectiveDuration;
  double get speed => playbackState.speed;
  RepeatMode get repeatMode => playbackState.repeatMode;
  int get albumFlowIndex => _albumFlowIndexBySource[_activeSource] ?? 0;
  bool get isAlbumFlowFlipped => _albumFlowFlipped;
  int get albumFlowBackSelectedIndex => _albumFlowBackSelectedIndex;
  String get albumFlowFilter => _albumFlowFilterBySource[_activeSource] ?? '';
  List<VoiceMemoModel> get memos => List.unmodifiable(_memos);

  List<AlbumModel> get currentAlbums =>
      _albumsBySource[_activeSource] ?? const [];

  /// 按当前音源独立关键词过滤后的 Album Flow 3D 专辑列表
  List<AlbumModel> get filteredAlbumFlowAlbums {
    final all = currentAlbums;
    final rawQuery = albumFlowFilter.trim().toLowerCase();
    if (rawQuery.isEmpty) return all;
    return all.where((album) {
      if (album.title.toLowerCase().contains(rawQuery)) return true;
      if (album.artist.toLowerCase().contains(rawQuery)) return true;
      for (final track in album.tracks) {
        if (track.title.toLowerCase().contains(rawQuery)) return true;
      }
      return false;
    }).toList(growable: false);
  }

  /// 设置或清空当前音源的 Album Flow 快捷检索过滤词
  void setAlbumFlowFilter(String query) {
    final cleaned = query.trim();
    if (cleaned.isEmpty) {
      _albumFlowFilterBySource.remove(_activeSource);
    } else {
      _albumFlowFilterBySource[_activeSource] = cleaned;
    }
    _albumFlowIndexBySource[_activeSource] = 0;
    _albumFlowFlipped = false;
    _albumFlowBackSelectedIndex = 0;
    notifyListeners();
  }

  /// 打开 Album Flow 快捷检索双模输入器（兼容纯转盘选字与系统键盘）
  void openAlbumFlowFilterInput() {
    openWheelTextInput(
      title: '筛选 Album Flow',
      hint: '输入专辑名、歌手或曲名 (留空显示全部)',
      initialValue: albumFlowFilter,
      onSubmitted: (val) async {
        setAlbumFlowFilter(val);
      },
    );
  }

  /// 翻转或合上当前聚焦的 Album Flow 3D 专辑卡片
  void toggleAlbumFlowFlip() {
    final visible = filteredAlbumFlowAlbums;
    if (visible.isEmpty) {
      openAlbumFlowFilterInput();
      return;
    }
    _albumFlowFlipped = !_albumFlowFlipped;
    _albumFlowBackSelectedIndex = 0;
    notifyListeners();
  }

  /// 触屏/鼠标直选 Album Flow 指定专辑（点击两侧卡片平滑聚焦，点击当前聚焦卡片经统一输入总线翻转）
  void selectAlbumFlowIndex(int index) {
    final visible = filteredAlbumFlowAlbums;
    if (visible.isEmpty) return;
    final clamped = index.clamp(0, visible.length - 1);
    if (clamped == albumFlowIndex && !_albumFlowFlipped) {
      inputBus.emit(PodInputAction.select);
      return;
    }
    _albumFlowIndexBySource[_activeSource] = clamped;
    _albumFlowFlipped = false;
    _albumFlowBackSelectedIndex = 0;
    notifyListeners();
  }

  /// Album Flow 翻转背面后的盲操菜单列表（曲目直接点播 + 快捷检索过滤）
  List<PodMenuItem> albumFlowBackItems(AlbumModel album) {
    final trackItems = List.generate(album.tracks.length, (i) {
      final track = album.tracks[i];
      final numLabel = track.trackNumber.toString().padLeft(2, '0');
      return PodMenuItem(
        title: '$numLabel. ${track.title}',
        trailing: _formatDuration(track.duration),
        hasChevron: false,
        onSelect: () {
          _albumFlowFlipped = false;
          _albumFlowBackSelectedIndex = 0;
          playQueue(album.tracks, startIndex: i, openNowPlaying: true);
        },
      );
    });

    return [
      ...trackItems,
      PodMenuItem(
        title: '🔍 检索过滤专辑',
        trailing: albumFlowFilter.isEmpty ? '全部' : albumFlowFilter,
        onSelect: openAlbumFlowFilterInput,
      ),
      if (albumFlowFilter.isNotEmpty)
        PodMenuItem(
          title: '✕ 清除当前筛选',
          trailing: '${currentAlbums.length} 专',
          hasChevron: false,
          onSelect: () => setAlbumFlowFilter(''),
        ),
      PodMenuItem(
        title: '↺ 翻转回专辑封面',
        hasChevron: false,
        onSelect: toggleAlbumFlowFlip,
      ),
    ];
  }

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
    final prevExternal = _activeExternalBackend;
    if (playbackState.isPlaying) {
      if (prevExternal != null) {
        await prevExternal.pause();
      } else {
        await playerEngine.pause();
      }
      _playbackBySource[_activeSource] =
          playbackState.copyWith(isPlaying: false);
    }
    unawaited(persistSourceSession(_activeSource));

    _activeSource = target;
    unawaited(_persistUiSettings());
    _capabilityNotice = null;
    _nowPlayingOverlay = NowPlayingOverlayMode.none;
    _nowPlayingSpeedScrubLocked = false;
    _albumFlowFlipped = false;
    _albumFlowBackSelectedIndex = 0;

    final targetState = playbackState;
    final targetTrack = targetState.currentTrack;
    final nextExternal = _activeExternalBackend;
    if (targetTrack != null && nextExternal == null) {
      final playable = await _resolveRelayTrackIfNeeded(targetTrack);
      if (playable != null) {
        await playerEngine.loadTrack(
          playable,
          initialPosition: targetState.position,
          autoPlay: false,
        );
        _engineLoadedTrackKey = '${_activeSource.name}:${targetTrack.id}';
        if (activeCapabilities.supportsPlaybackSpeed) {
          await playerEngine.setSpeed(targetState.speed);
        }
        unawaited(_hydrateLyricsIfNeeded(targetTrack));
      }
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
    } else {
      unawaited(_persistSourceFavorites(track.sourceType));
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
          PodMenuItem(
            title: '切换音源',
            trailing: _activeSource.label,
            onSelect: () => _push(PodPageType.switchSource, '切换音源'),
          ),
          PodMenuItem(
            title: '曲库管理',
            onSelect: () => _push(PodPageType.libraryManage, '曲库管理'),
          ),
        ];

      case PodPageType.libraryManage:
        final caps = activeCapabilities;
        return [
          if (caps.supportsFolderBrowse)
            PodMenuItem(
              title: '文件夹',
              trailing: '${(_foldersBySource[_activeSource] ?? const {}).length}',
              onSelect: () => _push(PodPageType.folders, '文件夹'),
            ),
          PodMenuItem(
            title: '播放队列',
            trailing: '${playbackState.queue.length}',
            onSelect: () => _push(PodPageType.queue, '播放队列'),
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
            title: '为当前专辑绑定动态封面',
            trailing: motionArtworkManager.hasCustomBinding(playingAlbum)
                ? '已绑'
                : 'MP4/GIF',
            hasChevron: false,
            onSelect: bindCurrentAlbumMotionArtwork,
          ),
          if (motionArtworkManager.hasCustomBinding(playingAlbum))
            PodMenuItem(
              title: '移除自定义动态封面',
              hasChevron: false,
              onSelect: clearCurrentAlbumMotionArtwork,
            ),
          if (_activeSource == AudioSourceType.subsonic) ...[
            PodMenuItem(
              title: subsonicSourceAdapter.isSyncing
                  ? '正在同步 Navidrome...'
                  : '同步 / 搜索远程曲库',
              trailing: subsonicSourceAdapter.activeSearchQuery.isNotEmpty
                  ? '筛选:${subsonicSourceAdapter.activeSearchQuery}'
                  : (subsonicSourceAdapter.config.isConfigured ? 'REST' : '未配置'),
              onSelect: () {
                if (!subsonicSourceAdapter.config.isConfigured) {
                  _push(PodPageType.subsonicSettings, 'Navidrome 配置');
                  return;
                }
                openWheelTextInput(
                  title: '检索 Navidrome 曲库',
                  hint: '留空直接完成可拉取全量首屏分页',
                  initialValue: subsonicSourceAdapter.activeSearchQuery,
                  onSubmitted: (q) async {
                    await syncSubsonicLibrary(query: q);
                  },
                );
              },
            ),
            if (subsonicSourceAdapter.hasMorePages)
              PodMenuItem(
                title: '+ 加载下一页远程曲库',
                trailing: '已载 ${currentTracks.length} 首',
                hasChevron: false,
                onSelect: () {
                  loadMoreSubsonicPage();
                },
              ),
            PodMenuItem(
              title: 'Navidrome 服务器配置',
              trailing: subsonicSourceAdapter.offlineCache.cachedTrackCount > 0
                  ? '离线 ${subsonicSourceAdapter.offlineCache.cachedTrackCount} 首'
                  : '',
              onSelect: () => _push(PodPageType.subsonicSettings, 'Navidrome 配置'),
            ),
          ],
          if (_activeSource == AudioSourceType.spotify) ...[
            PodMenuItem(
              title: spotifyAdapter.isSyncing
                  ? '正在同步 Spotify...'
                  : 'Spotify 授权与曲库',
              trailing: spotifyAdapter.remoteStatus.isConnected
                  ? 'AppRemote'
                  : spotifyAdapter.accountTierLabel,
              onSelect: () => _push(PodPageType.spotifySettings, 'Spotify 配置'),
            ),
          ],
          if (_activeSource == AudioSourceType.appleMusic) ...[
            PodMenuItem(
              title: appleMusicAdapter.isLinuxReceiverMode
                  ? 'AirPlay 2 投屏接收端'
                  : (appleMusicAdapter.isSyncing
                      ? '正在同步 Apple Music...'
                      : 'Apple Music 授权与资料库'),
              trailing: appleMusicAdapter.isLinuxReceiverMode
                  ? 'AirPlay 2'
                  : (appleMusicAdapter.isAuthorized ? '已授权' : 'MusicKit'),
              onSelect: () =>
                  _push(PodPageType.appleMusicSettings, 'Apple Music'),
            ),
          ],
          if (_activeSource == AudioSourceType.netease ||
              _activeSource == AudioSourceType.qqMusic) ...[
            PodMenuItem(
              title: '${_activeSource.label} 登录与同步',
              trailing: _relayAdapterFor(_activeSource).isLoggedIn
                  ? _relayAdapterFor(_activeSource)
                      .authClient
                      .session
                      .displayName
                  : '未登录',
              onSelect: () => _push(
                PodPageType.relaySettings,
                '${_activeSource.label} 配置',
                contextData: _activeSource,
              ),
            ),
          ],
          if (_activeSource == AudioSourceType.internetArchive ||
              _activeSource == AudioSourceType.jamendo ||
              _activeSource == AudioSourceType.soundcloud) ...[
            PodMenuItem(
              title: '检索 / 同步在线曲库',
              trailing: _activeSource.badge,
              onSelect: () => _push(
                PodPageType.openSourceSettings,
                '${_activeSource.label} 配置',
                contextData: _activeSource,
              ),
            ),
          ],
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
        final albumItems = currentAlbums.map((album) {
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
        if (_activeSource == AudioSourceType.subsonic &&
            subsonicSourceAdapter.hasMorePages) {
          albumItems.add(
            PodMenuItem(
              title: '+ 加载更多远程专辑...',
              trailing: 'Offset ${subsonicSourceAdapter.currentAlbumOffset}',
              hasChevron: false,
              onSelect: () {
                loadMoreSubsonicPage();
              },
            ),
          );
        }
        return albumItems;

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
        final songItems = List.generate(tracks.length, (i) {
          final track = tracks[i];
          final cachedTag = (_activeSource == AudioSourceType.subsonic &&
                  subsonicSourceAdapter.offlineCache.isTrackCached(track.id))
              ? '⬇ '
              : '';
          final favTag = track.isFavorite ? '♥ ' : '';
          return PodMenuItem(
            title: track.title,
            trailing: '$cachedTag$favTag${track.artist}',
            hasChevron: false,
            onSelect: () => playQueue(tracks, startIndex: i, openNowPlaying: true),
          );
        });
        if (_activeSource == AudioSourceType.subsonic &&
            subsonicSourceAdapter.hasMorePages) {
          songItems.add(
            PodMenuItem(
              title: '+ 加载更多远程单曲...',
              trailing: 'Offset ${subsonicSourceAdapter.currentSongOffset}',
              hasChevron: false,
              onSelect: () {
                loadMoreSubsonicPage();
              },
            ),
          );
        }
        return songItems;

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
        final canEdit = activeCapabilities.supportsQueueEdit;
        return [
          ...List.generate(q.length, (i) {
            final track = q[i];
            final isCur = i == playbackState.currentIndex;
            return PodMenuItem(
              title: '${isCur ? "▶ " : ""}${track.title}',
              trailing: track.artist,
              hasChevron: canEdit,
              onSelect: () {
                if (canEdit) {
                  _push(
                    PodPageType.queueTrackActions,
                    track.title,
                    contextData: i,
                  );
                } else {
                  playQueue(q, startIndex: i, openNowPlaying: true);
                }
              },
            );
          }),
          if (canEdit)
            PodMenuItem(
              title: '清空当前播放队列',
              trailing: '${q.length} 首',
              hasChevron: false,
              onSelect: () {
                clearQueue();
              },
            ),
        ];

      case PodPageType.queueTrackActions:
        final idx = (frame.contextData as int?) ?? 0;
        final q = playbackState.queue;
        if (idx < 0 || idx >= q.length) {
          return [
            PodMenuItem(
              title: '曲目已不在队列中',
              hasChevron: false,
              onSelect: _onMenu,
            ),
          ];
        }
        final target = q[idx];
        return [
          PodMenuItem(
            title: '立即播放此曲',
            hasChevron: false,
            onSelect: () {
              _stack.removeLast();
              playQueue(q, startIndex: idx, openNowPlaying: true);
            },
          ),
          if (idx != playbackState.currentIndex && q.length > 1)
            PodMenuItem(
              title: '移至下一首播放',
              hasChevron: false,
              onSelect: () {
                moveTrackToPlayNext(idx);
                _onMenu();
              },
            ),
          PodMenuItem(
            title: target.isFavorite ? '取消红心收藏' : '加入红心收藏',
            trailing: target.isFavorite ? '♥' : '♡',
            hasChevron: false,
            onSelect: () => toggleFavorite(target),
          ),
          PodMenuItem(
            title: '从播放队列中移除',
            hasChevron: false,
            onSelect: () {
              removeQueueTrackAt(idx);
              _onMenu();
            },
          ),
        ];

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
                ? '■ 停止录音 (${_formatSec(_recordingSeconds)})'
                : '● 开始新录音',
            hasChevron: false,
            onSelect: toggleMemoRecording,
          ),
          PodMenuItem(
            title: '录音编码格式',
            trailing: memoRecordingFormat,
            hasChevron: false,
            onSelect: toggleMemoFormat,
          ),
          ..._memos.map((m) {
            final isPlayingThis = _playingMemoId == m.id;
            return PodMenuItem(
              title: '${isPlayingThis ? "▶ " : ""}${m.title}',
              trailing: '${m.format} · ${m.formattedDuration}',
              onSelect: () => _push(
                PodPageType.voiceMemoDetail,
                m.title,
                contextData: m.id,
              ),
            );
          }),
        ];

      case PodPageType.voiceMemoDetail:
        final memoId = frame.contextData as String?;
        VoiceMemoModel? target;
        for (final m in _memos) {
          if (m.id == memoId) {
            target = m;
            break;
          }
        }
        if (target == null) {
          return [
            PodMenuItem(
              title: '录音已删除',
              hasChevron: false,
              onSelect: _onMenu,
            ),
          ];
        }
        final activeMemo = target;
        final isPlayingThis = _playingMemoId == activeMemo.id;
        return [
          PodMenuItem(
            title: isPlayingThis ? '■ 停止回放' : '▶ 回放此条录音',
            trailing: isPlayingThis
                ? '${_formatDuration(_memoPlaybackPosition)} / ${activeMemo.formattedDuration}'
                : activeMemo.formattedDuration,
            hasChevron: false,
            onSelect: () {
              if (isPlayingThis) {
                stopVoiceMemoPlayback();
              } else {
                playVoiceMemo(activeMemo);
              }
            },
          ),
          PodMenuItem(
            title: '删除此条录音',
            trailing: activeMemo.format,
            hasChevron: false,
            onSelect: () async {
              await deleteVoiceMemo(activeMemo.id);
              _onMenu();
            },
          ),
        ];

      case PodPageType.settings:
        return [
          PodMenuItem(
            title: '皮肤与外观',
            trailing: skinController.followSystemAppearance
                ? '跟随系统'
                : skinController.current.name.split(' ').first,
            onSelect: () => _push(PodPageType.skinPicker, '皮肤与外观'),
          ),
          PodMenuItem(
            title: '音源账号与服务器配置',
            trailing: subsonicSourceAdapter.config.isConfigured ? '已配置' : '配置',
            onSelect: () => _push(PodPageType.sourceAccounts, '音源配置'),
          ),
          PodMenuItem(
            title: '开发板全屏模式',
            trailing: skinController.hardwareFullScreenMode ? '开' : '关',
            hasChevron: false,
            onSelect: () {
              skinController.toggleHardwareMode();
              unawaited(_persistUiSettings());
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
            title: '播放倍速 (0.1x–2.0x)',
            trailing: activeCapabilities.supportsPlaybackSpeed
                ? '${speed.toStringAsFixed(1)}x'
                : '不支持',
            hasChevron: activeCapabilities.supportsPlaybackSpeed,
            onSelect: () {
              if (!activeCapabilities.supportsPlaybackSpeed) {
                showCapabilityNotice(_degradedHintFor('speed'));
                return;
              }
              _push(PodPageType.speedControl, '播放倍速');
            },
          ),
          PodMenuItem(
            title: '睡眠定时',
            trailing: sleepTimerLabel,
            hasChevron: false,
            onSelect: cycleSleepTimer,
          ),
        ];

      case PodPageType.sourceAccounts:
        final subCfg = subsonicSourceAdapter.config;
        final amStatus = appleMusicAdapter.platformStatus;
        return [
          PodMenuItem(
            title: 'Navidrome / OpenSubsonic',
            trailing: subCfg.isConfigured
                ? (subsonicSourceAdapter.lastPingResult?.ok == true
                    ? '在线'
                    : '已设凭证')
                : '未配置',
            onSelect: () =>
                _push(PodPageType.subsonicSettings, 'Navidrome 配置'),
          ),
          PodMenuItem(
            title: 'Apple Music (MusicKit)',
            trailing: appleMusicAdapter.isLinuxReceiverMode
                ? 'AirPlay 2'
                : (appleMusicAdapter.isAuthorized
                    ? '已授权'
                    : amStatus.authStatus.label),
            onSelect: () =>
                _push(PodPageType.appleMusicSettings, 'Apple Music'),
          ),
          PodMenuItem(
            title: '网易云音乐（直连 / 中继）',
            trailing: neteaseAdapter.isLoggedIn
                ? neteaseAdapter.authClient.session.displayName
                : '未登录',
            onSelect: () => _push(
              PodPageType.relaySettings,
              '网易云音乐配置',
              contextData: AudioSourceType.netease,
            ),
          ),
          PodMenuItem(
            title: 'QQ 音乐（直连 / 中继）',
            trailing: qqMusicAdapter.isLoggedIn
                ? qqMusicAdapter.authClient.session.displayName
                : '未登录',
            onSelect: () => _push(
              PodPageType.relaySettings,
              'QQ 音乐配置',
              contextData: AudioSourceType.qqMusic,
            ),
          ),
          PodMenuItem(
            title: 'Spotify (PKCE / Remote)',
            trailing: spotifyAdapter.remoteStatus.isConnected
                ? '已连接'
                : (spotifyAdapter.isLoggedIn
                    ? spotifyAdapter.accountTierLabel
                    : (spotifyAdapter.isConfigured ? '待授权' : '未配置')),
            onSelect: () => _push(PodPageType.spotifySettings, 'Spotify 配置'),
          ),
          PodMenuItem(
            title: 'Internet Archive',
            trailing: internetArchiveAdapter.hasRemoteCatalog ? '已同步' : '免Key公开',
            onSelect: () => _push(
              PodPageType.openSourceSettings,
              'Archive 公开档案',
              contextData: AudioSourceType.internetArchive,
            ),
          ),
          PodMenuItem(
            title: 'Jamendo 独立曲库与电台',
            trailing: jamendoAdapter.isConfigured ? '已设ID' : 'Client ID',
            onSelect: () => _push(
              PodPageType.openSourceSettings,
              'Jamendo 配置',
              contextData: AudioSourceType.jamendo,
            ),
          ),
          PodMenuItem(
            title: 'SoundCloud 公开流',
            trailing: soundCloudAdapter.isConfigured ? '已设ID' : 'Client ID',
            onSelect: () => _push(
              PodPageType.openSourceSettings,
              'SoundCloud 配置',
              contextData: AudioSourceType.soundcloud,
            ),
          ),
          PodMenuItem(
            title: '切换当前激活音源',
            trailing: _activeSource.label,
            onSelect: () => _push(PodPageType.switchSource, '切换音源'),
          ),
        ];

      case PodPageType.relaySettings:
        final source = (frame.contextData as AudioSourceType?) ??
            AudioSourceType.netease;
        final adapter = _relayAdapterFor(source);
        final isNetease = source == AudioSourceType.netease;
        return [
          PodMenuItem(
            title: '切换配置音源',
            trailing: isNetease ? '网易云 → QQ' : 'QQ → 网易云',
            hasChevron: false,
            onSelect: () {
              final other = isNetease
                  ? AudioSourceType.qqMusic
                  : AudioSourceType.netease;
              _stack.last = _MenuFrame(
                pageType: PodPageType.relaySettings,
                title: '${other.label} 配置',
                contextData: other,
              );
              notifyListeners();
            },
          ),
          PodMenuItem(
            title: '连接模式 / 中继地址',
            trailing: adapter.authClient.connectionLabel,
            onSelect: () => openWheelTextInput(
              title: '${source.label} 连接模式',
              hint: '填 direct（或留空）为手机直连，也可填自托管中继 http://...',
              initialValue: adapter.authClient.baseUrl,
              isUrlField: true,
              preferNativeKeyboard: true,
              onSubmitted: (val) => configureRelayBaseUrl(source, val),
            ),
          ),
          if (isNetease) ...[
            PodMenuItem(
              title: '手机号 + 短信验证码登录',
              trailing: adapter.isLoggedIn ? '可重新登录' : '推荐',
              hasChevron: false,
              onSelect: () => openWheelTextInput(
                title: '网易云手机号',
                hint: '输入 11 位手机号，下一步接收验证码',
                initialValue: '',
                preferNativeKeyboard: true,
                onSubmitted: (phone) async {
                  final cleaned = phone.replaceAll(RegExp(r'\D'), '');
                  if (cleaned.isEmpty) return;
                  final sent = await relaySendSmsCaptcha(cleaned);
                  if (!sent) return;
                  openWheelTextInput(
                    title: '短信验证码',
                    hint: '输入短信收到的验证码',
                    initialValue: '',
                    preferNativeKeyboard: true,
                    onSubmitted: (captcha) =>
                        relayLoginBySms(cleaned, captcha),
                  );
                },
              ),
            ),
            PodMenuItem(
              title: '手机号 + 密码登录',
              trailing: adapter.isLoggedIn ? '已登录' : '备选',
              hasChevron: false,
              onSelect: () => openWheelTextInput(
                title: '网易云手机号',
                hint: '输入 11 位手机号，下一步输入密码',
                initialValue: '',
                preferNativeKeyboard: true,
                onSubmitted: (phone) async {
                  final cleaned = phone.replaceAll(RegExp(r'\D'), '');
                  if (cleaned.isEmpty) {
                    showCapabilityNotice('请输入 11 位中国大陆手机号');
                    return;
                  }
                  openWheelTextInput(
                    title: '网易云登录密码',
                    hint: '输入网易云账号密码（仅做 MD5 传输不落盘）',
                    initialValue: '',
                    obscureText: true,
                    preferNativeKeyboard: true,
                    onSubmitted: (pwd) =>
                        relayLoginByPassword(cleaned, pwd),
                  );
                },
              ),
            ),
          ],
          PodMenuItem(
            title: isNetease ? '导入 MUSIC_U / Cookie 登录' : '导入 Cookie 登录',
            trailing: adapter.isLoggedIn ? '可重新导入' : '最稳定',
            hasChevron: false,
            onSelect: () => openWheelTextInput(
              title: isNetease ? '网易云 MUSIC_U / Cookie' : '${source.label} 登录 Cookie',
              hint: isNetease
                  ? '直接粘贴 MUSIC_U 的值，或完整 Cookie 字符串'
                  : '粘贴浏览器中登录后的完整 Cookie 字符串',
              initialValue: '',
              obscureText: true,
              preferNativeKeyboard: true,
              onSubmitted: (val) => relayLoginByCookie(source, val),
            ),
          ),
          if (adapter.isLoggedIn) ...[
            PodMenuItem(
              title: '校验登录态',
              trailing: adapter.authClient.session.displayName,
              hasChevron: false,
              onSelect: () => checkRelayStatus(source),
            ),
            PodMenuItem(
              title: adapter.isSyncing
                  ? '正在同步个人歌单...'
                  : '同步个人歌单与曲库',
              trailing: adapter.hasRemoteCatalog
                  ? '${_playlistsBySource[source]?.length ?? 0} 个歌单'
                  : '待同步',
              hasChevron: false,
              onSelect: () async {
                await syncRelayLibrary(source);
                if (adapter.hasRemoteCatalog) {
                  await switchSource(source);
                }
              },
            ),
          ],
          PodMenuItem(
            title: '能力边界与合规说明',
            trailing: '个人自用',
            hasChevron: false,
            onSelect: () =>
                showCapabilityNotice(adapter.capabilityNotices.join('；')),
          ),
          if (adapter.isLoggedIn)
            PodMenuItem(
              title: '退出并清除本地会话',
              hasChevron: false,
              onSelect: () => clearRelaySession(source),
            ),
        ];

      case PodPageType.openSourceSettings:
        final target = (frame.contextData as AudioSourceType?) ??
            AudioSourceType.internetArchive;
        if (target == AudioSourceType.internetArchive) {
          return [
            PodMenuItem(
              title: internetArchiveAdapter.isSyncing
                  ? '正在检索公开档案...'
                  : '检索公开音频档案',
              trailing: internetArchiveAdapter.activeQuery.isEmpty
                  ? '输入关键词'
                  : internetArchiveAdapter.activeQuery,
              onSelect: () => openWheelTextInput(
                title: '检索 Internet Archive',
                hint: '如 jazz / ambient / classical / beethoven',
                initialValue: internetArchiveAdapter.activeQuery,
                onSubmitted: (q) async {
                  await syncInternetArchiveCatalog(query: q);
                  if (internetArchiveAdapter.hasRemoteCatalog) {
                    await switchSource(AudioSourceType.internetArchive);
                  }
                },
              ),
            ),
            PodMenuItem(
              title: '一键加载热门公开档案',
              trailing: '免 Key 直连',
              hasChevron: false,
              onSelect: () async {
                await syncInternetArchiveCatalog();
                if (internetArchiveAdapter.hasRemoteCatalog) {
                  await switchSource(AudioSourceType.internetArchive);
                }
              },
            ),
          ];
        }
        if (target == AudioSourceType.jamendo) {
          return [
            PodMenuItem(
              title: 'Client ID 配置',
              trailing: jamendoAdapter.isConfigured ? '✓ 已配置' : '点击输入',
              onSelect: () => openWheelTextInput(
                title: 'Jamendo Client ID',
                hint: '填写 developer.jamendo.com 应用 Client ID',
                initialValue: jamendoAdapter.clientId,
                onSubmitted: configureJamendoClientId,
              ),
            ),
            PodMenuItem(
              title: jamendoAdapter.isSyncing
                  ? '正在拉取曲库与电台...'
                  : '同步独立曲库与电台流',
              trailing: jamendoAdapter.hasRemoteCatalog ? '已同步' : 'v3.0',
              hasChevron: false,
              onSelect: () async {
                await syncJamendoCatalog();
                if (jamendoAdapter.hasRemoteCatalog) {
                  await switchSource(AudioSourceType.jamendo);
                }
              },
            ),
            PodMenuItem(
              title: '按关键词检索 Jamendo',
              trailing: jamendoAdapter.activeQuery,
              onSelect: () => openWheelTextInput(
                title: '检索 Jamendo 独立音乐',
                hint: '输入曲名或风格关键字',
                initialValue: jamendoAdapter.activeQuery,
                onSubmitted: (q) async {
                  await syncJamendoCatalog(query: q);
                  if (jamendoAdapter.hasRemoteCatalog) {
                    await switchSource(AudioSourceType.jamendo);
                  }
                },
              ),
            ),
          ];
        }
        // SoundCloud 配置页
        return [
          PodMenuItem(
            title: 'Client ID 配置',
            trailing: soundCloudAdapter.isConfigured ? '✓ 已配置' : '点击输入',
            onSelect: () => openWheelTextInput(
              title: 'SoundCloud Client ID',
              hint: '填写公开流访问 Client ID',
              initialValue: soundCloudAdapter.clientId,
              onSubmitted: configureSoundCloudClientId,
            ),
          ),
          PodMenuItem(
            title: soundCloudAdapter.isSyncing
                ? '正在检索公开音频流...'
                : '检索 SoundCloud 公开曲目',
            trailing: soundCloudAdapter.activeQuery.isEmpty
                ? 'lofi'
                : soundCloudAdapter.activeQuery,
            onSelect: () => openWheelTextInput(
              title: '检索 SoundCloud',
              hint: '输入关键词拉取公开音频流',
              initialValue: soundCloudAdapter.activeQuery,
              onSubmitted: (q) async {
                await syncSoundCloudCatalog(query: q);
                if (soundCloudAdapter.hasRemoteCatalog) {
                  await switchSource(AudioSourceType.soundcloud);
                }
              },
            ),
          ),
          PodMenuItem(
            title: '一键加载推荐公开流',
            trailing: soundCloudAdapter.hasRemoteCatalog ? '已加载' : '',
            hasChevron: false,
            onSelect: () async {
              await syncSoundCloudCatalog();
              if (soundCloudAdapter.hasRemoteCatalog) {
                await switchSource(AudioSourceType.soundcloud);
              }
            },
          ),
        ];

      case PodPageType.appleMusicSettings:
        final status = appleMusicAdapter.platformStatus;
        final isLinux = appleMusicAdapter.isLinuxReceiverMode;
        return [
          PodMenuItem(
            title: isLinux
                ? 'AirPlay 2 接收模式'
                : (appleMusicAdapter.isAuthorized
                    ? '刷新 MusicKit 授权状态'
                    : '授权连接 Apple Music'),
            trailing: isLinux ? '仅接收' : status.authStatus.label,
            hasChevron: false,
            onSelect: () async {
              await authorizeAppleMusic();
            },
          ),
          PodMenuItem(
            title: appleMusicAdapter.isSyncing
                ? '正在同步 Apple Music...'
                : '同步资料库歌单与专辑',
            trailing: appleMusicAdapter.hasRemoteCatalog
                ? '${currentTracks.length} 首'
                : 'MusicKit',
            hasChevron: false,
            onSelect: () async {
              await syncAppleMusicLibrary();
              if (appleMusicAdapter.hasRemoteCatalog) {
                await switchSource(AudioSourceType.appleMusic);
              }
            },
          ),
          PodMenuItem(
            title: 'Developer Token (Android/API)',
            trailing: appleMusicAdapter.maskedDeveloperToken,
            onSelect: () => openWheelTextInput(
              title: 'Apple Developer Token',
              hint: 'iOS 可留空；Android/REST 需填写 JWT Token',
              initialValue: appleMusicAdapter.developerToken,
              obscureText: true,
              onSubmitted: configureAppleMusicDeveloperToken,
            ),
          ),
          PodMenuItem(
            title: '能力边界说明',
            trailing: '无倍速/无导出',
            hasChevron: false,
            onSelect: () {
              showCapabilityNotice(
                appleMusicAdapter.capabilityNotices.join('；'),
              );
            },
          ),
          if (appleMusicAdapter.isAuthorized ||
              appleMusicAdapter.hasRemoteCatalog)
            PodMenuItem(
              title: '退出并清除本地会话',
              hasChevron: false,
              onSelect: () {
                clearAppleMusicSession();
              },
            ),
        ];

      case PodPageType.spotifySettings:
        return [
          PodMenuItem(
            title: 'Client ID 配置',
            trailing: spotifyAdapter.maskedClientId,
            onSelect: () => openWheelTextInput(
              title: 'Spotify Client ID',
              hint: '填写 Spotify Developer Dashboard 应用 Client ID',
              initialValue: spotifyAdapter.clientId,
              onSubmitted: (val) =>
                  configureSpotifyCredentials(clientId: val),
            ),
          ),
          PodMenuItem(
            title: 'Redirect URI 回调地址',
            trailing: spotifyAdapter.redirectUri,
            onSelect: () => openWheelTextInput(
              title: 'Spotify Redirect URI',
              hint: '默认 ultrapod://spotify-callback',
              initialValue: spotifyAdapter.redirectUri,
              isUrlField: true,
              onSubmitted: (val) =>
                  configureSpotifyCredentials(redirectUri: val),
            ),
          ),
          PodMenuItem(
            title: spotifyAdapter.isLoggedIn
                ? '重新 OAuth PKCE 授权'
                : 'OAuth 2.0 (PKCE) 授权登录',
            trailing: spotifyAdapter.accountTierLabel,
            hasChevron: false,
            onSelect: () async {
              await authorizeSpotifyWithPkce();
            },
          ),
          PodMenuItem(
            title: '粘贴 OAuth 回调链接',
            trailing: '桌面/手动',
            onSelect: () => openWheelTextInput(
              title: '粘贴 Spotify 回调 URI',
              hint: 'ultrapod://spotify-callback?code=...&state=...',
              initialValue: '',
              isUrlField: true,
              onSubmitted: (val) async {
                if (val.trim().isNotEmpty) {
                  await completeSpotifyPkceCallback(val);
                }
              },
            ),
          ),
          PodMenuItem(
            title: spotifyAdapter.isSyncing
                ? '正在同步 Spotify...'
                : '同步歌单、收藏与专辑',
            trailing: spotifyAdapter.hasRemoteCatalog ? '已同步' : 'Web API',
            hasChevron: false,
            onSelect: () async {
              await syncSpotifyLibrary();
              if (spotifyAdapter.hasRemoteCatalog) {
                await switchSource(AudioSourceType.spotify);
              }
            },
          ),
          PodMenuItem(
            title: '连接本机 SpotifyAppRemote',
            trailing: spotifyAdapter.remoteStatus.connectionState.label,
            hasChevron: false,
            onSelect: () async {
              await connectSpotifyAppRemote();
            },
          ),
          if (spotifyAdapter.isLoggedIn || spotifyAdapter.hasRemoteCatalog)
            PodMenuItem(
              title: '退出登录并清除令牌',
              hasChevron: false,
              onSelect: () {
                logoutSpotify();
              },
            ),
        ];

      case PodPageType.subsonicSettings:
        final cfg = subsonicSourceAdapter.config;
        final cache = subsonicSourceAdapter.offlineCache;
        return [
          PodMenuItem(
            title: '服务器地址 (URL)',
            trailing: cfg.serverUrl.isEmpty ? '点击设置' : cfg.normalizedBaseUrl,
            onSelect: () => openWheelTextInput(
              title: 'Navidrome 地址',
              hint: '如 https://music.example.com 或 192.168.1.10:4533',
              initialValue: cfg.serverUrl,
              isUrlField: true,
              onSubmitted: (val) =>
                  configureSubsonicCredentials(serverUrl: val),
            ),
          ),
          PodMenuItem(
            title: '用户名 (Username)',
            trailing: cfg.username.isEmpty ? '点击设置' : cfg.username,
            onSelect: () => openWheelTextInput(
              title: 'Subsonic 用户名',
              hint: '输入 Navidrome / Gonic 登录账号',
              initialValue: cfg.username,
              onSubmitted: (val) =>
                  configureSubsonicCredentials(username: val),
            ),
          ),
          PodMenuItem(
            title: '密码 (生成加盐 Token)',
            trailing: cfg.token.isEmpty ? '未设置' : 'MD5+Salt ✓',
            onSelect: () => openWheelTextInput(
              title: '输入密码 (不存明文)',
              hint: '自动计算 MD5(password+salt) 安全保存',
              initialValue: '',
              obscureText: true,
              onSubmitted: (val) async {
                if (val.isNotEmpty) {
                  await configureSubsonicCredentials(password: val);
                }
              },
            ),
          ),
          PodMenuItem(
            title: '连通性测试 (Ping)',
            trailing: subsonicSourceAdapter.lastPingResult == null
                ? '测试'
                : (subsonicSourceAdapter.lastPingResult!.ok ? '✓ 正常' : '✕ 失败'),
            hasChevron: false,
            onSelect: () {
              testSubsonicConnection();
            },
          ),
          PodMenuItem(
            title: subsonicSourceAdapter.isSyncing
                ? '正在同步远程曲库...'
                : '立即同步远程曲库',
            trailing: subsonicSourceAdapter.hasRemoteCatalog
                ? '${subsonicSourceAdapter.currentAlbumOffset} 专'
                : '',
            hasChevron: false,
            onSelect: () async {
              final res = await syncSubsonicLibrary();
              if (res.ok && _activeSource != AudioSourceType.subsonic) {
                await switchSource(AudioSourceType.subsonic);
              }
            },
          ),
          if (cache.cachedTrackCount > 0)
            PodMenuItem(
              title: '清空离线下载缓存',
              trailing: '${cache.cachedTrackCount} 首 · ${cache.formattedSize}',
              hasChevron: false,
              onSelect: () {
                clearSubsonicOfflineCache();
              },
            )
          else
            PodMenuItem(
              title: '离线音频缓存',
              trailing: '0 首 (播放页可缓存)',
              hasChevron: false,
              onSelect: () {},
            ),
        ];

      case PodPageType.speedControl:
        const presets = [0.5, 0.8, 1.0, 1.2, 1.5, 2.0];
        return [
          PodMenuItem(
            title: '加速 (+0.1x)',
            trailing: '${speed.toStringAsFixed(1)}x',
            hasChevron: false,
            onSelect: () => adjustPlaybackSpeedByStep(1),
          ),
          PodMenuItem(
            title: '减速 (-0.1x)',
            trailing: '${speed.toStringAsFixed(1)}x',
            hasChevron: false,
            onSelect: () => adjustPlaybackSpeedByStep(-1),
          ),
          PodMenuItem(
            title: '重置标准倍速 (1.0x)',
            trailing: (speed - 1.0).abs() < 0.05 ? '✓' : '',
            hasChevron: false,
            onSelect: () => setPlaybackSpeed(1.0),
          ),
          ...presets.map(
            (p) => PodMenuItem(
              title: '预设 ${p.toStringAsFixed(1)}x',
              trailing: (speed - p).abs() < 0.05 ? '✓' : '',
              hasChevron: false,
              onSelect: () => setPlaybackSpeed(p),
            ),
          ),
        ];

      case PodPageType.skinPicker:
        final skinItems = List.generate(skinController.skins.length, (i) {
          final s = skinController.skins[i];
          final active =
              !skinController.followSystemAppearance && s.id == skinController.current.id;
          return PodMenuItem(
            title: s.name,
            trailing: active ? '✓' : (s.isBuiltin ? '' : 'ZIP'),
            hasChevron: false,
            onSelect: () {
              skinController.selectSkin(i);
              unawaited(_persistUiSettings());
              notifyListeners();
            },
          );
        });
        return [
          PodMenuItem(
            title: '跟随系统外观 (浅/深)',
            trailing: skinController.followSystemAppearance
                ? (skinController.systemBrightness == Brightness.light
                    ? '✓ 浅色'
                    : '✓ 深色')
                : '关',
            hasChevron: false,
            onSelect: () {
              skinController.toggleFollowSystemAppearance();
              unawaited(_persistUiSettings());
              notifyListeners();
            },
          ),
          ...skinItems,
          PodMenuItem(
            title: '+ 导入 .upskin 皮肤包',
            hasChevron: false,
            onSelect: () async {
              await skinController.pickAndImportUpskinFile();
              unawaited(_persistUiSettings());
              notifyListeners();
            },
          ),
          PodMenuItem(
            title: '+ 载入示例琥珀 .upskin',
            hasChevron: false,
            onSelect: () async {
              await skinController.importSampleUpskin(persist: true);
              unawaited(_persistUiSettings());
              notifyListeners();
            },
          ),
          if (!skinController.current.isBuiltin)
            PodMenuItem(
              title: '移除当前自定义皮肤',
              hasChevron: false,
              onSelect: () async {
                await skinController.removeCustomSkin(skinController.current.id);
                unawaited(_persistUiSettings());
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
      case PodPageType.wheelTextInput:
        return const [];
    }
  }

  String _degradedHintFor(String featureKey) {
    if (_activeSource == AudioSourceType.appleMusic) {
      return appleMusicAdapter.degradedFeatureHint(featureKey);
    }
    if (_activeSource == AudioSourceType.spotify) {
      return spotifyAdapter.degradedFeatureHint(featureKey);
    }
    switch (featureKey) {
      case 'speed':
        return '${_activeSource.label} 暂不支持 0.1x–2.0x 倍速播放';
      case 'offline':
        return '${_activeSource.label} 不支持离线文件导出';
      case 'queue':
        return '${_activeSource.label} 播放队列由远程客户端托管，不支持自由重排';
      case 'receiver':
        return '${_activeSource.label} 当前为投屏接收端模式，请在发射端设备控制';
      default:
        return '${_activeSource.label} 暂不支持此功能';
    }
  }

  /// Now Playing 快捷控制浮层（中心键进入）的盲操菜单项
  List<PodMenuItem> nowPlayingControlItems() {
    final track = playingTrack;
    final canSpeed = activeCapabilities.supportsPlaybackSpeed;
    final canQueueEdit = activeCapabilities.supportsQueueEdit;
    final canOfflineSubsonic = track != null &&
        activeCapabilities.supportsOfflineCache &&
        track.sourceType == AudioSourceType.subsonic;
    final showOfflineDegraded =
        track != null && !activeCapabilities.supportsOfflineCache &&
        (track.sourceType == AudioSourceType.appleMusic ||
            track.sourceType == AudioSourceType.spotify);
    final alreadyOffline = canOfflineSubsonic &&
        subsonicSourceAdapter.offlineCache.isTrackCached(track.id);
    return [
      PodMenuItem(
        title: '播放模式',
        trailing: repeatMode.label,
        hasChevron: false,
        onSelect: cycleRepeatMode,
      ),
      PodMenuItem(
        title: _nowPlayingSpeedScrubLocked ? '● 转盘精调倍速中' : '播放倍速 (0.1x–2.0x)',
        trailing: canSpeed ? '${speed.toStringAsFixed(1)}x' : '不支持(DRM)',
        hasChevron: false,
        onSelect: () {
          if (!canSpeed) {
            showCapabilityNotice(_degradedHintFor('speed'));
            return;
          }
          _nowPlayingSpeedScrubLocked = !_nowPlayingSpeedScrubLocked;
          notifyListeners();
        },
      ),
      PodMenuItem(
        title: '睡眠定时',
        trailing: sleepTimerLabel,
        hasChevron: false,
        onSelect: cycleSleepTimer,
      ),
      if (track != null)
        PodMenuItem(
          title: '红心收藏',
          trailing: track.isFavorite ? '♥ 已收藏' : '♡ 收藏',
          hasChevron: false,
          onSelect: () => toggleFavorite(track),
        ),
      if (canOfflineSubsonic)
        PodMenuItem(
          title: _isDownloadingOffline ? '正在下载离线缓存...' : '离线无损缓存',
          trailing: alreadyOffline ? '✓ 已缓存' : '⬇ 下载',
          hasChevron: false,
          onSelect: () {
            if (!alreadyOffline) {
              downloadTrackForOffline(track);
            }
          },
        ),
      if (showOfflineDegraded)
        PodMenuItem(
          title: '离线文件导出',
          trailing: '受 DRM 限制',
          hasChevron: false,
          onSelect: () => showCapabilityNotice(_degradedHintFor('offline')),
        ),
      PodMenuItem(
        title: '播放队列管理',
        trailing: canQueueEdit ? '${playbackState.queue.length} 首' : '只读',
        onSelect: () {
          if (!canQueueEdit) {
            showCapabilityNotice(_degradedHintFor('queue'));
          }
          _nowPlayingSpeedScrubLocked = false;
          _nowPlayingOverlay = NowPlayingOverlayMode.none;
          _push(PodPageType.queue, '播放队列');
        },
      ),
      PodMenuItem(
        title: '全屏动态封面',
        trailing: _isFullScreenDynamicCover ? '开' : '关',
        hasChevron: false,
        onSelect: toggleFullScreenDynamicCover,
      ),
      PodMenuItem(
        title: '绑定动态封面',
        trailing: motionArtworkManager.hasCustomBinding(playingAlbum)
            ? '已绑'
            : 'MP4/GIF',
        hasChevron: false,
        onSelect: bindCurrentAlbumMotionArtwork,
      ),
      if (motionArtworkManager.hasCustomBinding(playingAlbum))
        PodMenuItem(
          title: '移除自定义动态封面',
          hasChevron: false,
          onSelect: clearCurrentAlbumMotionArtwork,
        ),
      PodMenuItem(
        title: '返回封面视图',
        hasChevron: false,
        onSelect: () {
          _nowPlayingSpeedScrubLocked = false;
          _nowPlayingOverlay = NowPlayingOverlayMode.none;
          notifyListeners();
        },
      ),
    ];
  }

  /// 装载并播放指定曲目队列（写入当前激活音源的独立会话）
  Future<void> playQueue(
    List<TrackModel> tracks, {
    int startIndex = 0,
    bool openNowPlaying = false,
  }) async {
    if (tracks.isEmpty) return;
    if (activeCapabilities.isReceiverOnly) {
      showCapabilityNotice(_degradedHintFor('receiver'));
      return;
    }
    _playingMemoId = null;
    _memoPlaybackPosition = Duration.zero;
    _capabilityNotice = null;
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

    final external = _activeExternalBackend;
    if (external != null) {
      await playerEngine.pause();
      await external.playQueue(tracks, startIndex: idx);
    } else {
      final playable = await _resolveRelayTrackIfNeeded(selected);
      if (playable != null) {
        await playerEngine.loadTrack(
          playable,
          initialPosition: Duration.zero,
          autoPlay: true,
        );
        _engineLoadedTrackKey = '${_activeSource.name}:${selected.id}';
        if (activeCapabilities.supportsPlaybackSpeed) {
          await playerEngine.setSpeed(playbackState.speed);
        }
      }
    }
    unawaited(persistSourceSession(_activeSource));
    unawaited(_hydrateLyricsIfNeeded(selected));
  }

  /// 从当前激活音源队列移除指定下标曲目
  Future<void> removeQueueTrackAt(int index) async {
    if (!activeCapabilities.supportsQueueEdit) {
      showCapabilityNotice(_degradedHintFor('queue'));
      return;
    }
    final cur = playbackState;
    if (index < 0 || index >= cur.queue.length) return;

    final updated = List<TrackModel>.from(cur.queue)..removeAt(index);
    if (updated.isEmpty) {
      await clearQueue();
      return;
    }

    final removedCurrent = index == cur.currentIndex;
    var nextIdx = cur.currentIndex;
    if (index < cur.currentIndex) {
      nextIdx = cur.currentIndex - 1;
    } else if (nextIdx >= updated.length) {
      nextIdx = 0;
    }

    _playbackBySource[_activeSource] = cur.copyWith(
      queue: List<TrackModel>.unmodifiable(updated),
      currentIndex: nextIdx,
      shuffledOrder: _buildShuffledOrder(updated.length, anchorIndex: nextIdx),
    );
    if (removedCurrent) {
      await _jumpToQueueIndex(nextIdx, autoPlay: cur.isPlaying);
    } else {
      notifyListeners();
    }
  }

  /// 将队列中某首曲目移至当前播放曲目之后（下一首播放）
  void moveTrackToPlayNext(int index) {
    if (!activeCapabilities.supportsQueueEdit) {
      showCapabilityNotice(_degradedHintFor('queue'));
      return;
    }
    final cur = playbackState;
    if (index < 0 ||
        index >= cur.queue.length ||
        index == cur.currentIndex ||
        cur.queue.length <= 1) {
      return;
    }

    final list = List<TrackModel>.from(cur.queue);
    final moving = list.removeAt(index);
    var curIdx = cur.currentIndex;
    if (index < curIdx) {
      curIdx--;
    }
    final insertPos = (curIdx + 1).clamp(0, list.length);
    list.insert(insertPos, moving);

    _playbackBySource[_activeSource] = cur.copyWith(
      queue: List<TrackModel>.unmodifiable(list),
      currentIndex: curIdx,
      shuffledOrder: _buildShuffledOrder(list.length, anchorIndex: curIdx),
    );
    notifyListeners();
  }

  /// 清空当前激活音源播放队列并停止播放
  Future<void> clearQueue() async {
    if (!activeCapabilities.supportsQueueEdit) {
      showCapabilityNotice(_degradedHintFor('queue'));
      return;
    }
    _playbackBySource[_activeSource] = playbackState.copyWith(
      queue: const [],
      currentIndex: 0,
      isPlaying: false,
      position: Duration.zero,
      shuffledOrder: const [],
    );
    await playerEngine.stop();
    notifyListeners();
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
    unawaited(persistSourceSession(_activeSource));
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double newSpeed) async {
    if (!activeCapabilities.supportsPlaybackSpeed) {
      showCapabilityNotice(_degradedHintFor('speed'));
      return;
    }
    final clamped = (newSpeed.clamp(0.1, 2.0) * 10).round() / 10.0;
    _playbackBySource[_activeSource] = playbackState.copyWith(speed: clamped);
    await playerEngine.setSpeed(clamped);
    unawaited(persistSourceSession(_activeSource));
    notifyListeners();
  }

  /// 按 0.1x 步进调节播放倍速（完整覆盖 0.1x–2.0x）
  Future<void> adjustPlaybackSpeedByStep(int deltaSteps) {
    return setPlaybackSpeed(speed + deltaSteps * 0.1);
  }

  /// 循环切换睡眠定时档位（关闭 / 15m / 30m / 45m / 60m / 播完本曲）
  void cycleSleepTimer() {
    final nextIdx = (_sleepPreset.index + 1) % SleepTimerPreset.values.length;
    final preset = SleepTimerPreset.values[nextIdx];
    _sleepPreset = preset;
    switch (preset) {
      case SleepTimerPreset.off:
        setSleepTimer(null);
        break;
      case SleepTimerPreset.min15:
        setSleepTimer(const Duration(minutes: 15));
        break;
      case SleepTimerPreset.min30:
        setSleepTimer(const Duration(minutes: 30));
        break;
      case SleepTimerPreset.min45:
        setSleepTimer(const Duration(minutes: 45));
        break;
      case SleepTimerPreset.min60:
        setSleepTimer(const Duration(minutes: 60));
        break;
      case SleepTimerPreset.endOfTrack:
        setSleepTimer(null, stopAfterTrack: true);
        break;
    }
  }

  /// 设置自定义睡眠定时器或本曲结束自动暂停
  void setSleepTimer(Duration? duration, {bool stopAfterTrack = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (duration == null && !stopAfterTrack) {
      _sleepPreset = SleepTimerPreset.off;
    }

    _playbackBySource[_activeSource] = playbackState.copyWith(
      sleepTimerRemaining: duration,
      stopAfterCurrentTrack: stopAfterTrack,
    );

    if (duration != null && duration.inSeconds > 0) {
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
        final rem = playbackState.sleepTimerRemaining;
        if (rem == null) {
          timer.cancel();
          return;
        }
        final nextSec = rem.inSeconds - 1;
        if (nextSec <= 0) {
          timer.cancel();
          _sleepTimer = null;
          _sleepPreset = SleepTimerPreset.off;
          _playbackBySource[_activeSource] = playbackState.copyWith(
            sleepTimerRemaining: null,
            stopAfterCurrentTrack: false,
            isPlaying: false,
          );
          await playerEngine.pause();
          notifyListeners();
        } else {
          _playbackBySource[_activeSource] = playbackState.copyWith(
            sleepTimerRemaining: Duration(seconds: nextSec),
          );
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  Future<void> seekToPosition(Duration targetPos) async {
    if (activeCapabilities.isReceiverOnly) {
      showCapabilityNotice(_degradedHintFor('receiver'));
      return;
    }
    final totalMs = duration.inMilliseconds;
    final clampedMs =
        totalMs > 0 ? targetPos.inMilliseconds.clamp(0, totalMs) : 0;
    final safePos = Duration(milliseconds: clampedMs);
    _playbackBySource[_activeSource] =
        playbackState.copyWith(position: safePos);
    notifyListeners();
    final external = _activeExternalBackend;
    if (external != null) {
      await external.seek(safePos);
    } else {
      await playerEngine.seek(safePos);
    }
    unawaited(persistSourceSession(_activeSource));
  }

  Future<void> seekByFractionDelta(double fractionDelta) async {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return;
    final nextProgress = (progress + fractionDelta).clamp(0.0, 0.995);
    final targetPos = Duration(milliseconds: (totalMs * nextProgress).round());
    await seekToPosition(targetPos);
  }

  Future<void> togglePlayPause() async {
    if (activeCapabilities.isReceiverOnly) {
      showCapabilityNotice(_degradedHintFor('receiver'));
      return;
    }
    final cur = playbackState;
    final external = _activeExternalBackend;
    if (cur.isPlaying) {
      _playbackBySource[_activeSource] = cur.copyWith(isPlaying: false);
      notifyListeners();
      if (external != null) {
        await external.pause();
      } else {
        await playerEngine.pause();
      }
      unawaited(persistSourceSession(_activeSource));
    } else {
      final track = cur.currentTrack;
      if (track == null && currentTracks.isNotEmpty) {
        await playQueue(currentTracks, startIndex: 0);
        return;
      }
      _playbackBySource[_activeSource] = cur.copyWith(isPlaying: true);
      notifyListeners();
      if (external != null) {
        await playerEngine.pause();
        await external.play();
      } else {
        final trackKey = track != null ? '${_activeSource.name}:${track.id}' : null;
        if (track != null && _engineLoadedTrackKey != trackKey) {
          final playable = await _resolveRelayTrackIfNeeded(track);
          if (playable != null) {
            await playerEngine.loadTrack(
              playable,
              initialPosition: cur.position,
              autoPlay: true,
            );
            _engineLoadedTrackKey = trackKey;
            if (activeCapabilities.supportsPlaybackSpeed) {
              await playerEngine.setSpeed(cur.speed);
            }
          }
        } else {
          await playerEngine.play();
        }
      }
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
        _wheelInputSession = null;
        _albumFlowFlipped = false;
        _isFullScreenDynamicCover = false;
        _lastTransitionIsPush = false;
        _stack
          ..clear()
          ..add(_MenuFrame(pageType: PodPageType.mainMenu, title: 'UltraPod'));
        notifyListeners();
        break;
      case PodInputAction.playPause:
        if (currentPage == PodPageType.wheelTextInput &&
            _wheelInputSession != null) {
          _commitWheelTextInput();
          return;
        }
        if (currentPage == PodPageType.albumFlow && !_albumFlowFlipped) {
          final visible = filteredAlbumFlowAlbums;
          if (visible.isNotEmpty) {
            final focused = visible[albumFlowIndex.clamp(0, visible.length - 1)];
            if (focused.tracks.isNotEmpty) {
              playQueue(focused.tracks, startIndex: 0, openNowPlaying: true);
              return;
            }
          }
        }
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
    if (currentPage == PodPageType.wheelTextInput &&
        _wheelInputSession != null) {
      final session = _wheelInputSession!;
      final len = session.tokens.length;
      if (len == 0) return;
      session.cursorIndex = ((session.cursorIndex + delta) % len + len) % len;
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.albumFlow) {
      final visible = filteredAlbumFlowAlbums;
      if (visible.isEmpty) return;
      if (_albumFlowFlipped) {
        final focused = visible[albumFlowIndex.clamp(0, visible.length - 1)];
        final backItems = albumFlowBackItems(focused);
        if (backItems.isEmpty) return;
        _albumFlowBackSelectedIndex =
            (_albumFlowBackSelectedIndex + delta).clamp(0, backItems.length - 1);
        notifyListeners();
        return;
      }
      final clampedCur = albumFlowIndex.clamp(0, visible.length - 1);
      _albumFlowIndexBySource[_activeSource] =
          (clampedCur + delta).clamp(0, visible.length - 1);
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.nowPlaying) {
      if (_nowPlayingOverlay == NowPlayingOverlayMode.controls) {
        if (_nowPlayingSpeedScrubLocked) {
          adjustPlaybackSpeedByStep(delta);
        } else {
          final controls = nowPlayingControlItems();
          if (controls.isNotEmpty) {
            _nowPlayingControlIndex =
                (_nowPlayingControlIndex + delta).clamp(0, controls.length - 1);
            notifyListeners();
          }
        }
        return;
      }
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
    if (currentPage == PodPageType.wheelTextInput &&
        _wheelInputSession != null) {
      final session = _wheelInputSession!;
      final tokens = session.tokens;
      if (tokens.isEmpty) return;
      final token = tokens[session.cursorIndex.clamp(0, tokens.length - 1)];
      switch (token.kind) {
        case WheelInputTokenKind.submit:
          _commitWheelTextInput();
          return;
        case WheelInputTokenKind.nativeKeyboard:
          session.requestNativeDialog = true;
          notifyListeners();
          return;
        case WheelInputTokenKind.backspace:
          if (session.text.isNotEmpty) {
            final runes = session.text.runes.toList();
            runes.removeLast();
            session.text = String.fromCharCodes(runes);
            notifyListeners();
          }
          return;
        case WheelInputTokenKind.clear:
          session.text = '';
          notifyListeners();
          return;
        case WheelInputTokenKind.preset:
        case WheelInputTokenKind.character:
          session.text = '${session.text}${token.value}';
          notifyListeners();
          return;
      }
    }
    if (currentPage == PodPageType.albumFlow) {
      final visible = filteredAlbumFlowAlbums;
      if (visible.isEmpty) {
        openAlbumFlowFilterInput();
        return;
      }
      if (!_albumFlowFlipped) {
        toggleAlbumFlowFlip();
        return;
      }
      final focused = visible[albumFlowIndex.clamp(0, visible.length - 1)];
      final backItems = albumFlowBackItems(focused);
      if (backItems.isNotEmpty) {
        final idx = _albumFlowBackSelectedIndex.clamp(0, backItems.length - 1);
        backItems[idx].onSelect();
      }
      return;
    }
    if (currentPage == PodPageType.nowPlaying) {
      if (_nowPlayingOverlay == NowPlayingOverlayMode.none) {
        _nowPlayingOverlay = NowPlayingOverlayMode.lyrics;
        notifyListeners();
        return;
      }
      if (_nowPlayingOverlay == NowPlayingOverlayMode.lyrics) {
        _nowPlayingOverlay = NowPlayingOverlayMode.controls;
        _nowPlayingControlIndex = 0;
        _nowPlayingSpeedScrubLocked = false;
        notifyListeners();
        return;
      }
      final controls = nowPlayingControlItems();
      if (controls.isNotEmpty) {
        final idx = _nowPlayingControlIndex.clamp(0, controls.length - 1);
        controls[idx].onSelect();
      }
      return;
    }
    final items = currentItems();
    if (items.isEmpty) return;
    final idx = _stack.last.selectedIndex.clamp(0, items.length - 1);
    items[idx].onSelect();
  }

  void _onMenu() {
    if (currentPage == PodPageType.wheelTextInput) {
      _wheelInputSession = null;
      if (_stack.length > 1) {
        _lastTransitionIsPush = false;
        _stack.removeLast();
        notifyListeners();
      }
      return;
    }
    if (currentPage == PodPageType.albumFlow && _albumFlowFlipped) {
      _albumFlowFlipped = false;
      _albumFlowBackSelectedIndex = 0;
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.nowPlaying &&
        _nowPlayingOverlay != NowPlayingOverlayMode.none) {
      if (_nowPlayingSpeedScrubLocked) {
        _nowPlayingSpeedScrubLocked = false;
      } else {
        _nowPlayingOverlay = NowPlayingOverlayMode.none;
      }
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.nowPlaying && _isFullScreenDynamicCover) {
      _isFullScreenDynamicCover = false;
      notifyListeners();
      return;
    }
    if (_stack.length > 1) {
      _lastTransitionIsPush = false;
      _stack.removeLast();
      notifyListeners();
    }
  }

  /// 快捷跳转：打开当前歌曲所属专辑的曲目页
  void openCurrentAlbum() {
    final album = playingAlbum;
    if (currentPage == PodPageType.albumTracks &&
        _stack.last.contextData == album.id) {
      return;
    }
    _push(
      PodPageType.albumTracks,
      album.title,
      contextData: album.id,
    );
  }

  /// 快捷跳转：打开全幅正在播放封面页
  void openNowPlaying() {
    if (currentPage == PodPageType.nowPlaying) return;
    _nowPlayingOverlay = NowPlayingOverlayMode.none;
    _nowPlayingSpeedScrubLocked = false;
    _push(PodPageType.nowPlaying, '正在播放');
  }

  /// 触屏/鼠标直选菜单项（选中并可选经由统一输入总线触发确认进入）
  void selectMenuIndex(int index, {bool activate = false}) {
    final items = currentItems();
    if (items.isEmpty) return;
    final clamped = index.clamp(0, items.length - 1);
    final changed = _stack.last.selectedIndex != clamped;
    _stack.last.selectedIndex = clamped;
    if (changed || !activate) {
      notifyListeners();
    }
    if (activate) {
      inputBus.emit(PodInputAction.select);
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
    if (cur.stopAfterCurrentTrack) {
      _sleepPreset = SleepTimerPreset.off;
      _playbackBySource[_activeSource] = cur.copyWith(
        stopAfterCurrentTrack: false,
        isPlaying: false,
      );
      await playerEngine.pause();
      notifyListeners();
      return;
    }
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
    final external = _activeExternalBackend;
    if (external != null) {
      await playerEngine.pause();
      await external.playQueue(cur.queue, startIndex: clamped);
      if (!autoPlay) {
        await external.pause();
      }
    } else {
      final playable = await _resolveRelayTrackIfNeeded(track);
      if (playable != null) {
        await playerEngine.loadTrack(
          playable,
          initialPosition: Duration.zero,
          autoPlay: autoPlay,
        );
        _engineLoadedTrackKey = '${_activeSource.name}:${track.id}';
      }
    }
    unawaited(persistSourceSession(_activeSource));
    unawaited(_hydrateLyricsIfNeeded(track));
  }

  static List<int> _buildShuffledOrder(int length, {required int anchorIndex}) {
    if (length <= 0) return const [];
    final rest = <int>[
      for (var i = 0; i < length; i++)
        if (i != anchorIndex) i,
    ]..shuffle(math.Random());
    return [anchorIndex.clamp(0, length - 1), ...rest];
  }

  /// 切换语音备忘录录音编码格式（M4A / WAV）
  void toggleMemoFormat() {
    if (_isRecordingMemo) return;
    _memoPreferWav = !_memoPreferWav;
    notifyListeners();
  }

  /// 开始或停止语音备忘录录制（支持实时振幅波形采样与 SQLite 持久化）
  Future<void> toggleMemoRecording() async {
    if (_isRecordingMemo) {
      _recordTimer?.cancel();
      _recordTimer = null;
      final savedPath = await voiceRecorder.stopRecording();
      final effectiveSec = math.max(1, _recordingSeconds);
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');

      final memo = VoiceMemoModel(
        id: 'memo-${now.millisecondsSinceEpoch}',
        title: '语音备忘 #${_memos.length + 1}',
        filePath: savedPath,
        format: memoRecordingFormat,
        duration: Duration(seconds: effectiveSec),
        createdAt: now,
        createdLabel: '今天 $hh:$mm',
        waveformPeaks: _downsamplePeaks(_allRecordedPeaks, targetCount: 16),
      );
      _memos.insert(0, memo);
      _isRecordingMemo = false;
      _recordingSeconds = 0;
      _liveRecordingPeaks.clear();
      _allRecordedPeaks.clear();
      notifyListeners();

      try {
        await libraryStore.upsertVoiceMemo(memo);
      } catch (_) {}
      return;
    }

    // 录音前暂停任何正在进行的音乐或备忘录回放
    if (_playingMemoId != null) {
      await stopVoiceMemoPlayback();
    } else if (isPlaying) {
      await togglePlayPause();
    }

    _liveRecordingPeaks.clear();
    _allRecordedPeaks.clear();
    _isRecordingMemo = true;
    _recordingSeconds = 0;
    notifyListeners();

    await voiceRecorder.startRecording(preferWav: _memoPreferWav);
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _recordingSeconds++;
      notifyListeners();
    });
  }

  /// 独立回放指定语音备忘录（严格保护当前音乐音源的队列与断点不被污染）
  Future<void> playVoiceMemo(VoiceMemoModel memo) async {
    if (_isRecordingMemo) {
      await toggleMemoRecording();
    }
    if (playbackState.isPlaying) {
      _playbackBySource[_activeSource] =
          playbackState.copyWith(isPlaying: false);
    }

    _playingMemoId = memo.id;
    _memoPlaybackPosition = Duration.zero;
    notifyListeners();

    final memoTrack = TrackModel(
      id: memo.id,
      sourceType: AudioSourceType.local,
      title: memo.title,
      artist: '语音备忘录',
      album: memo.format,
      albumId: 'voice-memos',
      duration: memo.duration.inSeconds > 0
          ? memo.duration
          : const Duration(seconds: 5),
      uri: memo.filePath,
      format: memo.format,
    );
    await playerEngine.loadTrack(
      memoTrack,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
  }

  /// 停止语音备忘录回放并恢复原激活音乐音源的断点状态
  Future<void> stopVoiceMemoPlayback() async {
    if (_playingMemoId == null) return;
    _playingMemoId = null;
    _memoPlaybackPosition = Duration.zero;
    await playerEngine.pause();
    await _restoreMusicTrackAfterMemo();
    notifyListeners();
  }

  Future<void> _restoreMusicTrackAfterMemo() async {
    final cur = playbackState;
    final musicTrack = cur.currentTrack;
    if (musicTrack != null) {
      final playable = await _resolveRelayTrackIfNeeded(musicTrack);
      if (playable != null) {
        await playerEngine.loadTrack(
          playable,
          initialPosition: cur.position,
          autoPlay: false,
        );
      }
      if (activeCapabilities.supportsPlaybackSpeed) {
        await playerEngine.setSpeed(cur.speed);
      }
    }
  }

  /// 删除指定语音备忘录（同步清理 SQLite 记录与本地音频文件）
  Future<void> deleteVoiceMemo(String memoId) async {
    if (_playingMemoId == memoId) {
      await stopVoiceMemoPlayback();
    }
    final idx = _memos.indexWhere((m) => m.id == memoId);
    if (idx < 0) return;
    final removed = _memos.removeAt(idx);
    notifyListeners();

    try {
      await libraryStore.deleteVoiceMemo(memoId);
    } catch (_) {}
    await RecordVoiceRecorderEngine.removeFile(removed.filePath);
  }

  static List<double> _downsamplePeaks(
    List<double> raw, {
    required int targetCount,
  }) {
    if (raw.isEmpty) {
      return const [0.28, 0.52, 0.76, 0.44, 0.68, 0.35, 0.60, 0.40];
    }
    if (raw.length <= targetCount) {
      return List<double>.unmodifiable(raw);
    }
    final step = raw.length / targetCount;
    return List<double>.generate(targetCount, (i) {
      final idx = (i * step).floor().clamp(0, raw.length - 1);
      return (raw[idx] * 100).round() / 100.0;
    }, growable: false);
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
    _memoAmpSub.cancel();
    for (final sub in _externalPlaybackSubs) {
      sub.cancel();
    }
    _externalPlaybackSubs.clear();
    for (final adapter in _adapters.values) {
      adapter.externalPlayback?.dispose();
    }
    neteaseAdapter.dispose();
    qqMusicAdapter.dispose();
    _sleepTimer?.cancel();
    _recordTimer?.cancel();
    voiceRecorder.dispose();
    motionArtworkManager.dispose();
    libraryStore.close();
    playerEngine.dispose();
    super.dispose();
  }
}
