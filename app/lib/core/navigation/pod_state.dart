import 'dart:async';
import 'package:flutter/material.dart';
import '../input/pod_input_bus.dart';
import '../skin/skin_model.dart';

/// 支持的音源枚举（严格遵循多音源隔离原则）
enum AudioSourceType {
  local('本地音乐', 'LOCAL', Icons.sd_storage_outlined),
  subsonic('Navidrome', 'SUBSONIC', Icons.dns_outlined),
  spotify('Spotify', 'SPOTIFY', Icons.graphic_eq),
  appleMusic('Apple Music', 'APPLE', Icons.music_note),
  openArchive('开放曲库', 'ARCHIVE', Icons.public);

  final String label;
  final String badge;
  final IconData icon;
  const AudioSourceType(this.label, this.badge, this.icon);
}

/// 播放模式
enum RepeatMode {
  sequential('顺序播放'),
  repeatAll('列表循环'),
  repeatOne('单曲循环'),
  shuffle('随机播放');

  final String label;
  const RepeatMode(this.label);
}

/// 模拟专辑数据（用于列表与 Album Flow 展示）
class DemoAlbum {
  final String id;
  final String title;
  final String artist;
  final String year;
  final Color coverPrimary;
  final Color coverSecondary;
  final List<String> tracks;

  const DemoAlbum({
    required this.id,
    required this.title,
    required this.artist,
    required this.year,
    required this.coverPrimary,
    required this.coverSecondary,
    required this.tracks,
  });
}

/// 模拟语音备忘录条目
class DemoMemo {
  final String title;
  final String duration;
  final String date;
  const DemoMemo(this.title, this.duration, this.date);
}

/// 菜单页面类型
enum PodPageType {
  mainMenu,
  musicMenu,
  playlists,
  artists,
  albums,
  songs,
  switchSource,
  albumFlow,
  voiceMemos,
  nowPlaying,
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
  int selectedIndex;

  _MenuFrame({
    required this.pageType,
    required this.title,
  }) : selectedIndex = 0;
}

/// 核心交互状态机：连接 PodInputBus 与经典 iPod 导航栈
class PodController extends ChangeNotifier {
  final PodInputBus inputBus;
  final SkinController skinController;
  late final StreamSubscription<PodInputAction> _sub;

  final List<_MenuFrame> _stack = [
    _MenuFrame(pageType: PodPageType.mainMenu, title: 'UltraPod'),
  ];
  bool _lastTransitionIsPush = true;

  AudioSourceType _activeSource = AudioSourceType.local;
  bool _isPlaying = true;
  bool _showLyrics = false;
  bool _isRecordingMemo = false;
  int _recordingSeconds = 0;
  Timer? _playTimer;
  Timer? _recordTimer;

  int _currentAlbumIndex = 0;
  int _currentTrackIndex = 0;
  int _albumFlowIndex = 0;
  double _progress = 0.36;
  double _speed = 1.0;
  RepeatMode _repeatMode = RepeatMode.repeatAll;

  final List<DemoMemo> _memos = [
    const DemoMemo('2026-12-06 灵感哼唱 #1', '00:42', '今天 02:18'),
    const DemoMemo('会议纪要片段', '03:15', '昨天 19:40'),
    const DemoMemo('吉他和弦 Demo', '01:08', '12-03'),
  ];

  static const Map<AudioSourceType, List<DemoAlbum>> _sourceCatalog = {
    AudioSourceType.local: [
      DemoAlbum(
        id: 'l1',
        title: 'Midnight Analog',
        artist: 'City Tape',
        year: '2007',
        coverPrimary: Color(0xFF1E3A8A),
        coverSecondary: Color(0xFF38BDF8),
        tracks: ['Neon Walkman', 'Click Wheel Dreams', 'Cassette Rain', 'Track 04'],
      ),
      DemoAlbum(
        id: 'l2',
        title: 'Silver Aluminum',
        artist: 'Mono Craft',
        year: '2009',
        coverPrimary: Color(0xFF374151),
        coverSecondary: Color(0xFFD1D5DB),
        tracks: ['Brushed Metal', '01:45 AM', 'Headphone Jack'],
      ),
      DemoAlbum(
        id: 'l3',
        title: 'Sunset Drive',
        artist: 'FM 88.4',
        year: '2005',
        coverPrimary: Color(0xFF9A3412),
        coverSecondary: Color(0xFFFB923C),
        tracks: ['Coastline', 'Golden Hour', 'Static Glow'],
      ),
      DemoAlbum(
        id: 'l4',
        title: 'Lossless Archive',
        artist: 'Studio Master',
        year: '2012',
        coverPrimary: Color(0xFF065F46),
        coverSecondary: Color(0xFF34D399),
        tracks: ['FLAC 24bit Test', 'Warm Tube', 'Silent Room'],
      ),
    ],
    AudioSourceType.subsonic: [
      DemoAlbum(
        id: 's1',
        title: 'Home NAS Collection',
        artist: 'Navidrome Server',
        year: '2024',
        coverPrimary: Color(0xFF312E81),
        coverSecondary: Color(0xFF818CF8),
        tracks: ['OpenSubsonic Stream', 'FLAC Direct', 'Remote Library'],
      ),
      DemoAlbum(
        id: 's2',
        title: 'Late Night Jazz',
        artist: 'Blue Note Trio',
        year: '1998',
        coverPrimary: Color(0xFF4C1D95),
        coverSecondary: Color(0xFFC084FC),
        tracks: ['Velvet Sax', 'Rainy Corner', 'Midnight Bass'],
      ),
    ],
    AudioSourceType.spotify: [
      DemoAlbum(
        id: 'sp1',
        title: 'Spotify Connect Mix',
        artist: 'Discover Weekly',
        year: '2026',
        coverPrimary: Color(0xFF14532D),
        coverSecondary: Color(0xFF1DB954),
        tracks: ['Green Pulse', 'Algorithm Free', 'Daily Mix 01'],
      ),
    ],
    AudioSourceType.appleMusic: [
      DemoAlbum(
        id: 'am1',
        title: 'Spatial Classics',
        artist: 'Apple Music Library',
        year: '2025',
        coverPrimary: Color(0xFF881337),
        coverSecondary: Color(0xFFFB7185),
        tracks: ['Lossless ALAC', 'AirPlay 2 Ready', 'MusicKit Track'],
      ),
    ],
    AudioSourceType.openArchive: [
      DemoAlbum(
        id: 'oa1',
        title: 'Public Domain Tapes',
        artist: 'Internet Archive / Jamendo',
        year: '1978',
        coverPrimary: Color(0xFF78350F),
        coverSecondary: Color(0xFFFBBF24),
        tracks: ['78rpm Vinyl Transfer', 'CC-BY Ambient', 'Radio Static'],
      ),
    ],
  };

  PodController({
    required this.inputBus,
    required this.skinController,
  }) {
    _sub = inputBus.stream.listen(_handleInput);
    _startMockProgress();
  }

  PodPageType get currentPage => _stack.last.pageType;
  String get currentTitle => _stack.last.title;
  int get selectedIndex => _stack.last.selectedIndex;
  int get stackDepth => _stack.length;
  bool get lastTransitionIsPush => _lastTransitionIsPush;
  AudioSourceType get activeSource => _activeSource;
  bool get isPlaying => _isPlaying;
  bool get showLyrics => _showLyrics;
  bool get isRecordingMemo => _isRecordingMemo;
  int get recordingSeconds => _recordingSeconds;
  double get progress => _progress;
  double get speed => _speed;
  RepeatMode get repeatMode => _repeatMode;
  int get albumFlowIndex => _albumFlowIndex;
  List<DemoMemo> get memos => List.unmodifiable(_memos);

  List<DemoAlbum> get currentAlbums =>
      _sourceCatalog[_activeSource] ?? _sourceCatalog[AudioSourceType.local]!;

  DemoAlbum get playingAlbum {
    final list = currentAlbums;
    return list[_currentAlbumIndex.clamp(0, list.length - 1)];
  }

  String get playingTrackTitle {
    final tracks = playingAlbum.tracks;
    return tracks[_currentTrackIndex.clamp(0, tracks.length - 1)];
  }

  void _startMockProgress() {
    _playTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_isPlaying) {
        _progress += 0.004 * _speed;
        if (_progress >= 1.0) {
          _progress = 0.0;
          _nextTrack();
        } else {
          notifyListeners();
        }
      }
    });
  }

  List<PodMenuItem> currentItems() {
    switch (currentPage) {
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
            onSelect: () => _push(PodPageType.playlists, '播放列表'),
          ),
          PodMenuItem(
            title: '艺术家',
            onSelect: () => _push(PodPageType.artists, '艺术家'),
          ),
          PodMenuItem(
            title: '专辑',
            onSelect: () => _push(PodPageType.albums, '专辑'),
          ),
          PodMenuItem(
            title: '歌曲',
            onSelect: () => _push(PodPageType.songs, '歌曲'),
          ),
          PodMenuItem(
            title: '切换音源',
            trailing: _activeSource.label,
            onSelect: () => _push(PodPageType.switchSource, '切换音源'),
          ),
        ];
      case PodPageType.playlists:
        return [
          PodMenuItem(
            title: '${_activeSource.label} 红心收藏',
            onSelect: () => _playAndOpen(0, 0),
          ),
          PodMenuItem(
            title: '深夜散步歌单',
            onSelect: () => _playAndOpen(0, 1 % currentAlbums.first.tracks.length),
          ),
        ];
      case PodPageType.artists:
        return currentAlbums
            .map((a) => PodMenuItem(
                  title: a.artist,
                  onSelect: () => _playAndOpen(currentAlbums.indexOf(a), 0),
                ))
            .toList();
      case PodPageType.albums:
        return currentAlbums
            .map((a) => PodMenuItem(
                  title: a.title,
                  trailing: a.year,
                  onSelect: () => _playAndOpen(currentAlbums.indexOf(a), 0),
                ))
            .toList();
      case PodPageType.songs:
        final items = <PodMenuItem>[];
        for (var ai = 0; ai < currentAlbums.length; ai++) {
          final album = currentAlbums[ai];
          for (var ti = 0; ti < album.tracks.length; ti++) {
            items.add(PodMenuItem(
              title: album.tracks[ti],
              trailing: album.artist,
              hasChevron: false,
              onSelect: () => _playAndOpen(ai, ti),
            ));
          }
        }
        return items;
      case PodPageType.switchSource:
        return AudioSourceType.values
            .map((src) => PodMenuItem(
                  title: src.label,
                  trailing: src == _activeSource ? '✓' : src.badge,
                  hasChevron: false,
                  onSelect: () {
                    _activeSource = src;
                    _currentAlbumIndex = 0;
                    _currentTrackIndex = 0;
                    _albumFlowIndex = 0;
                    _progress = 0.0;
                    notifyListeners();
                  },
                ))
            .toList();
      case PodPageType.voiceMemos:
        return [
          PodMenuItem(
            title: _isRecordingMemo ? '停止录音 (${_formatSec(_recordingSeconds)})' : '● 开始新录音',
            hasChevron: false,
            onSelect: _toggleMemoRecording,
          ),
          ..._memos.map((m) => PodMenuItem(
                title: m.title,
                trailing: m.duration,
                hasChevron: false,
                onSelect: () {},
              )),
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
            trailing: _repeatMode.label,
            hasChevron: false,
            onSelect: () {
              final next = (_repeatMode.index + 1) % RepeatMode.values.length;
              _repeatMode = RepeatMode.values[next];
              notifyListeners();
            },
          ),
          PodMenuItem(
            title: '播放倍速',
            trailing: '${_speed.toStringAsFixed(1)}x',
            hasChevron: false,
            onSelect: () {
              _speed = _speed >= 2.0 ? 0.5 : (_speed + 0.5);
              notifyListeners();
            },
          ),
        ];
      case PodPageType.skinPicker:
        return List.generate(skinController.skins.length, (i) {
          final s = skinController.skins[i];
          final active = s.id == skinController.current.id;
          return PodMenuItem(
            title: s.name,
            trailing: active ? '✓' : '',
            hasChevron: false,
            onSelect: () {
              skinController.selectSkin(i);
              notifyListeners();
            },
          );
        });
      case PodPageType.albumFlow:
      case PodPageType.nowPlaying:
        return const [];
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
        _isPlaying = !_isPlaying;
        notifyListeners();
        break;
      case PodInputAction.nextTrack:
        _nextTrack();
        break;
      case PodInputAction.prevTrack:
        _prevTrack();
        break;
    }
  }

  void _onScroll(int delta) {
    if (currentPage == PodPageType.albumFlow) {
      final len = currentAlbums.length;
      _albumFlowIndex = (_albumFlowIndex + delta).clamp(0, len - 1);
      notifyListeners();
      return;
    }
    if (currentPage == PodPageType.nowPlaying) {
      _progress = (_progress + delta * 0.04).clamp(0.0, 0.99);
      notifyListeners();
      return;
    }
    final items = currentItems();
    if (items.isEmpty) return;
    final frame = _stack.last;
    frame.selectedIndex = (frame.selectedIndex + delta).clamp(0, items.length - 1);
    notifyListeners();
  }

  void _onSelect() {
    if (currentPage == PodPageType.albumFlow) {
      _playAndOpen(_albumFlowIndex, 0);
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

  void _push(PodPageType type, String title) {
    _lastTransitionIsPush = true;
    _stack.add(_MenuFrame(pageType: type, title: title));
    notifyListeners();
  }

  void _playAndOpen(int albumIndex, int trackIndex) {
    _currentAlbumIndex = albumIndex;
    _currentTrackIndex = trackIndex;
    _progress = 0.0;
    _isPlaying = true;
    _push(PodPageType.nowPlaying, '正在播放');
  }

  void _nextTrack() {
    final tracks = playingAlbum.tracks;
    if (_currentTrackIndex + 1 < tracks.length) {
      _currentTrackIndex++;
    } else {
      _currentTrackIndex = 0;
      _currentAlbumIndex = (_currentAlbumIndex + 1) % currentAlbums.length;
    }
    _progress = 0.0;
    notifyListeners();
  }

  void _prevTrack() {
    if (_progress > 0.1) {
      _progress = 0.0;
    } else if (_currentTrackIndex > 0) {
      _currentTrackIndex--;
      _progress = 0.0;
    } else {
      _currentAlbumIndex =
          (_currentAlbumIndex - 1 + currentAlbums.length) % currentAlbums.length;
      _currentTrackIndex = playingAlbum.tracks.length - 1;
      _progress = 0.0;
    }
    notifyListeners();
  }

  void _toggleMemoRecording() {
    if (_isRecordingMemo) {
      _recordTimer?.cancel();
      _memos.insert(
        0,
        DemoMemo(
          '新语音备忘 #${_memos.length + 1}',
          _formatSec(_recordingSeconds),
          '刚刚',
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

  @override
  void dispose() {
    _sub.cancel();
    _playTimer?.cancel();
    _recordTimer?.cancel();
    super.dispose();
  }
}
