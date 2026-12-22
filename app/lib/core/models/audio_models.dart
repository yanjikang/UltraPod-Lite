import 'dart:typed_data';
import 'package:flutter/material.dart';

/// 支持的音源枚举（严格遵循多音源隔离原则：曲库、歌单、收藏、队列与断点进度互不混洗）
enum AudioSourceType {
  local('本地音乐', 'LOCAL', Icons.sd_storage_outlined),
  subsonic('Navidrome', 'SUBSONIC', Icons.dns_outlined),
  spotify('Spotify', 'SPOTIFY', Icons.graphic_eq),
  appleMusic('Apple Music', 'APPLE', Icons.music_note),
  soundcloud('SoundCloud', 'SCLOUD', Icons.cloud_outlined),
  jamendo('Jamendo', 'JAMENDO', Icons.album_outlined),
  internetArchive('Internet Archive', 'ARCHIVE', Icons.public),
  netease('网易云音乐', 'NETEASE', Icons.disc_full),
  qqMusic('QQ 音乐', 'QQMUSIC', Icons.queue_music);

  final String label;
  final String badge;
  final IconData icon;
  const AudioSourceType(this.label, this.badge, this.icon);

  static AudioSourceType fromName(String? raw) {
    for (final value in AudioSourceType.values) {
      if (value.name == raw) return value;
    }
    return AudioSourceType.local;
  }
}

/// 4 种经典播放模式
enum RepeatMode {
  sequential('顺序播放'),
  repeatAll('列表循环'),
  repeatOne('单曲循环'),
  shuffle('随机播放');

  final String label;
  const RepeatMode(this.label);
}

/// 音源能力边界声明（避免在 UI 层散落 if (source == ...) 硬编码判断）
class SourceCapabilities {
  final bool canSearch;
  final bool supportsLyrics;
  final bool supportsOfflineCache;
  final bool supportsPlaybackSpeed;
  final bool supportsFolderBrowse;
  final bool supportsDirectControl;
  final bool supportsQueueEdit;
  final bool supportsLocalScan;
  final bool isReceiverOnly;

  const SourceCapabilities({
    this.canSearch = true,
    this.supportsLyrics = true,
    this.supportsOfflineCache = false,
    this.supportsPlaybackSpeed = true,
    this.supportsFolderBrowse = false,
    this.supportsDirectControl = true,
    this.supportsQueueEdit = true,
    this.supportsLocalScan = false,
    this.isReceiverOnly = false,
  });
}

/// 标准单曲数据模型
class TrackModel {
  final String id;
  final AudioSourceType sourceType;
  final String title;
  final String artist;
  final String album;
  final String albumId;
  final int trackNumber;
  final Duration duration;
  final String? uri;
  final String? folderPath;
  final Uint8List? artworkBytes;
  final String? artworkPath;
  final String? motionArtworkUrl;
  final String? motionArtworkPath;
  final Color coverPrimary;
  final Color coverSecondary;
  final String? lyrics;
  final String format;
  final bool isFavorite;

  const TrackModel({
    required this.id,
    required this.sourceType,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumId,
    this.trackNumber = 1,
    this.duration = const Duration(seconds: 228),
    this.uri,
    this.folderPath,
    this.artworkBytes,
    this.artworkPath,
    this.motionArtworkUrl,
    this.motionArtworkPath,
    this.coverPrimary = const Color(0xFF1E3A8A),
    this.coverSecondary = const Color(0xFF38BDF8),
    this.lyrics,
    this.format = 'FLAC',
    this.isFavorite = false,
  });

  TrackModel copyWith({
    String? id,
    AudioSourceType? sourceType,
    String? title,
    String? artist,
    String? album,
    String? albumId,
    int? trackNumber,
    Duration? duration,
    String? uri,
    String? folderPath,
    Uint8List? artworkBytes,
    String? artworkPath,
    String? motionArtworkUrl,
    String? motionArtworkPath,
    Color? coverPrimary,
    Color? coverSecondary,
    String? lyrics,
    String? format,
    bool? isFavorite,
  }) {
    return TrackModel(
      id: id ?? this.id,
      sourceType: sourceType ?? this.sourceType,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumId: albumId ?? this.albumId,
      trackNumber: trackNumber ?? this.trackNumber,
      duration: duration ?? this.duration,
      uri: uri ?? this.uri,
      folderPath: folderPath ?? this.folderPath,
      artworkBytes: artworkBytes ?? this.artworkBytes,
      artworkPath: artworkPath ?? this.artworkPath,
      motionArtworkUrl: motionArtworkUrl ?? this.motionArtworkUrl,
      motionArtworkPath: motionArtworkPath ?? this.motionArtworkPath,
      coverPrimary: coverPrimary ?? this.coverPrimary,
      coverSecondary: coverSecondary ?? this.coverSecondary,
      lyrics: lyrics ?? this.lyrics,
      format: format ?? this.format,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  Map<String, Object?> toSqlMap() {
    return {
      'id': id,
      'source_type': sourceType.name,
      'title': title,
      'artist': artist,
      'album': album,
      'album_id': albumId,
      'track_number': trackNumber,
      'duration_ms': duration.inMilliseconds,
      'uri': uri,
      'folder_path': folderPath,
      'artwork_bytes': artworkBytes,
      'artwork_path': artworkPath,
      'motion_artwork_url': motionArtworkUrl,
      'motion_artwork_path': motionArtworkPath,
      'cover_primary': coverPrimary.toARGB32(),
      'cover_secondary': coverSecondary.toARGB32(),
      'lyrics': lyrics,
      'format': format,
      'is_favorite': isFavorite ? 1 : 0,
    };
  }

  factory TrackModel.fromSqlMap(Map<String, Object?> map) {
    final rawArtwork = map['artwork_bytes'];
    Uint8List? artBytes;
    if (rawArtwork is Uint8List) {
      artBytes = rawArtwork;
    } else if (rawArtwork is List<int>) {
      artBytes = Uint8List.fromList(rawArtwork);
    }

    return TrackModel(
      id: (map['id'] as String?) ?? '',
      sourceType: AudioSourceType.fromName(map['source_type'] as String?),
      title: (map['title'] as String?) ?? '未知曲目',
      artist: (map['artist'] as String?) ?? '未知艺术家',
      album: (map['album'] as String?) ?? '未知专辑',
      albumId: (map['album_id'] as String?) ?? 'unknown-album',
      trackNumber: (map['track_number'] as num?)?.toInt() ?? 1,
      duration: Duration(
        milliseconds: (map['duration_ms'] as num?)?.toInt() ?? 228000,
      ),
      uri: map['uri'] as String?,
      folderPath: map['folder_path'] as String?,
      artworkBytes: artBytes,
      artworkPath: map['artwork_path'] as String?,
      motionArtworkUrl: map['motion_artwork_url'] as String?,
      motionArtworkPath: map['motion_artwork_path'] as String?,
      coverPrimary: Color(
        (map['cover_primary'] as num?)?.toInt() ?? 0xFF1E3A8A,
      ),
      coverSecondary: Color(
        (map['cover_secondary'] as num?)?.toInt() ?? 0xFF38BDF8,
      ),
      lyrics: map['lyrics'] as String?,
      format: (map['format'] as String?) ?? 'MP3',
      isFavorite: ((map['is_favorite'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

/// 标准专辑数据模型
class AlbumModel {
  final String id;
  final AudioSourceType sourceType;
  final String title;
  final String artist;
  final String year;
  final Uint8List? artworkBytes;
  final String? artworkPath;
  final String? motionArtworkUrl;
  final String? motionArtworkPath;
  final Color coverPrimary;
  final Color coverSecondary;
  final List<TrackModel> tracks;

  const AlbumModel({
    required this.id,
    required this.sourceType,
    required this.title,
    required this.artist,
    this.year = '未知年份',
    this.artworkBytes,
    this.artworkPath,
    this.motionArtworkUrl,
    this.motionArtworkPath,
    this.coverPrimary = const Color(0xFF1E3A8A),
    this.coverSecondary = const Color(0xFF38BDF8),
    required this.tracks,
  });

  AlbumModel copyWith({
    String? id,
    AudioSourceType? sourceType,
    String? title,
    String? artist,
    String? year,
    Uint8List? artworkBytes,
    String? artworkPath,
    String? motionArtworkUrl,
    String? motionArtworkPath,
    Color? coverPrimary,
    Color? coverSecondary,
    List<TrackModel>? tracks,
  }) {
    return AlbumModel(
      id: id ?? this.id,
      sourceType: sourceType ?? this.sourceType,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      year: year ?? this.year,
      artworkBytes: artworkBytes ?? this.artworkBytes,
      artworkPath: artworkPath ?? this.artworkPath,
      motionArtworkUrl: motionArtworkUrl ?? this.motionArtworkUrl,
      motionArtworkPath: motionArtworkPath ?? this.motionArtworkPath,
      coverPrimary: coverPrimary ?? this.coverPrimary,
      coverSecondary: coverSecondary ?? this.coverSecondary,
      tracks: tracks ?? this.tracks,
    );
  }
}

/// 标准艺术家数据模型
class ArtistModel {
  final String id;
  final AudioSourceType sourceType;
  final String name;
  final List<AlbumModel> albums;
  final List<TrackModel> tracks;

  const ArtistModel({
    required this.id,
    required this.sourceType,
    required this.name,
    required this.albums,
    required this.tracks,
  });

  int get trackCount => tracks.length;
  int get albumCount => albums.length;
}

/// 标准歌单数据模型（按音源独立维护）
class PlaylistModel {
  final String id;
  final AudioSourceType sourceType;
  final String name;
  final String? description;
  final List<String> trackIds;
  final bool isBuiltinFavorite;

  const PlaylistModel({
    required this.id,
    required this.sourceType,
    required this.name,
    this.description,
    required this.trackIds,
    this.isBuiltinFavorite = false,
  });

  PlaylistModel copyWith({
    String? id,
    AudioSourceType? sourceType,
    String? name,
    String? description,
    List<String>? trackIds,
    bool? isBuiltinFavorite,
  }) {
    return PlaylistModel(
      id: id ?? this.id,
      sourceType: sourceType ?? this.sourceType,
      name: name ?? this.name,
      description: description ?? this.description,
      trackIds: trackIds ?? this.trackIds,
      isBuiltinFavorite: isBuiltinFavorite ?? this.isBuiltinFavorite,
    );
  }
}

/// 音源独立播放会话与断点状态模型
class PlaybackState {
  final AudioSourceType sourceType;
  final List<TrackModel> queue;
  final int currentIndex;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double speed;
  final RepeatMode repeatMode;
  final List<int> shuffledOrder;
  final Duration? sleepTimerRemaining;
  final bool stopAfterCurrentTrack;
  final String? errorMessage;

  const PlaybackState({
    required this.sourceType,
    this.queue = const [],
    this.currentIndex = 0,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = const Duration(seconds: 228),
    this.speed = 1.0,
    this.repeatMode = RepeatMode.repeatAll,
    this.shuffledOrder = const [],
    this.sleepTimerRemaining,
    this.stopAfterCurrentTrack = false,
    this.errorMessage,
  });

  TrackModel? get currentTrack {
    if (queue.isEmpty) return null;
    return queue[currentIndex.clamp(0, queue.length - 1)];
  }

  Duration get effectiveDuration {
    if (duration.inMilliseconds > 0) return duration;
    final trackDur = currentTrack?.duration ?? const Duration(seconds: 228);
    return trackDur.inMilliseconds > 0 ? trackDur : const Duration(seconds: 228);
  }

  double get progress {
    final totalMs = effectiveDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  static const Object _unset = Object();

  PlaybackState copyWith({
    AudioSourceType? sourceType,
    List<TrackModel>? queue,
    int? currentIndex,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    double? speed,
    RepeatMode? repeatMode,
    List<int>? shuffledOrder,
    Object? sleepTimerRemaining = _unset,
    bool? stopAfterCurrentTrack,
    Object? errorMessage = _unset,
  }) {
    return PlaybackState(
      sourceType: sourceType ?? this.sourceType,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: (speed ?? this.speed).clamp(0.1, 2.0),
      repeatMode: repeatMode ?? this.repeatMode,
      shuffledOrder: shuffledOrder ?? this.shuffledOrder,
      sleepTimerRemaining: identical(sleepTimerRemaining, _unset)
          ? this.sleepTimerRemaining
          : sleepTimerRemaining as Duration?,
      stopAfterCurrentTrack:
          stopAfterCurrentTrack ?? this.stopAfterCurrentTrack,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

/// 语音备忘录数据模型
class VoiceMemoModel {
  final String id;
  final String title;
  final String? filePath;
  final String format;
  final Duration duration;
  final DateTime createdAt;
  final String createdLabel;
  final List<double> waveformPeaks;

  const VoiceMemoModel({
    required this.id,
    required this.title,
    this.filePath,
    this.format = 'M4A',
    required this.duration,
    required this.createdAt,
    required this.createdLabel,
    this.waveformPeaks = const [],
  });

  String get formattedDuration {
    final totalSec = duration.inSeconds;
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
