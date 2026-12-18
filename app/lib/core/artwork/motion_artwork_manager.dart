import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import '../models/audio_models.dart';
import '../../sources/local/local_library_store.dart';

/// 动态封面媒体类型
enum MotionArtworkMediaKind {
  /// 无动态视频/动图源，使用 Tier 3（Apple Music 经典构图：主封面 + 流动模糊融合底）
  proceduralFallback,

  /// 循环视频（MP4 / WebM / MOV / HLS `.m3u8`），使用 `video_player` 静音循环播放
  video,

  /// 动图（GIF / APNG / WebP），使用 `Image.memory` / `Image.network` 原生循环播放
  animatedImage,
}

/// 经三级优先级（官方/伴生 -> 用户自定义绑定 -> 全自动活封面兜底）解析后的动态封面描述
class ResolvedMotionArtwork {
  final MotionArtworkMediaKind kind;
  final String? sourcePath;
  final String? sourceUrl;
  final Uint8List? memoryBytes;
  final String originLabel;

  const ResolvedMotionArtwork({
    required this.kind,
    this.sourcePath,
    this.sourceUrl,
    this.memoryBytes,
    required this.originLabel,
  });

  bool get isVideo => kind == MotionArtworkMediaKind.video;
  bool get isAnimatedImage => kind == MotionArtworkMediaKind.animatedImage;
  bool get hasCustomOrNativeMedia =>
      kind != MotionArtworkMediaKind.proceduralFallback;
}

/// 单条自定义绑定记录（用于任意音源的任意专辑持久化绑定动态封面）
class MotionArtworkBinding {
  final String? path;
  final String? url;
  final Uint8List? memoryBytes;

  const MotionArtworkBinding({
    this.path,
    this.url,
    this.memoryBytes,
  });

  bool get isEmpty =>
      (path == null || path!.trim().isEmpty) &&
      (url == null || url!.trim().isEmpty) &&
      (memoryBytes == null || memoryBytes!.isEmpty);

  Map<String, Object?> toJson() => {
        if (path != null && path!.isNotEmpty) 'path': path,
        if (url != null && url!.isNotEmpty) 'url': url,
      };

  static MotionArtworkBinding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = (raw['path'] as String?)?.trim();
    final url = (raw['url'] as String?)?.trim();
    if ((path == null || path.isEmpty) && (url == null || url.isEmpty)) {
      return null;
    }
    return MotionArtworkBinding(
      path: path?.isNotEmpty == true ? path : null,
      url: url?.isNotEmpty == true ? url : null,
    );
  }
}

/// 全音源统一三层动态封面解析与自定义绑定管理器
class MotionArtworkManager extends ChangeNotifier {
  static const String settingsKey = 'motion_artwork_bindings_v1';
  static const Set<String> videoExtensions = {'mp4', 'webm', 'mov', 'm3u8'};
  static const Set<String> animatedImageExtensions = {'gif', 'webp', 'apng'};
  static const List<String> pickerExtensions = [
    'mp4',
    'webm',
    'mov',
    'gif',
    'webp',
  ];

  final Map<String, MotionArtworkBinding> _bindings = {};
  LocalLibraryStore? _store;
  bool _restored = false;

  /// 为指定音源专辑生成隔离绑定键
  static String bindingKey(AudioSourceType sourceType, String albumId) =>
      '${sourceType.name}:$albumId';

  /// 根据路径或 URL 扩展名识别动态封面类型
  static MotionArtworkMediaKind classifySource(String? rawSource) {
    if (rawSource == null || rawSource.trim().isEmpty) {
      return MotionArtworkMediaKind.proceduralFallback;
    }
    final clean = rawSource.trim().toLowerCase();
    final withoutQuery = clean.split('?').first.split('#').first;
    final dotIdx = withoutQuery.lastIndexOf('.');
    if (dotIdx < 0 || dotIdx == withoutQuery.length - 1) {
      return MotionArtworkMediaKind.proceduralFallback;
    }
    final ext = withoutQuery.substring(dotIdx + 1);
    if (videoExtensions.contains(ext)) return MotionArtworkMediaKind.video;
    if (animatedImageExtensions.contains(ext)) {
      return MotionArtworkMediaKind.animatedImage;
    }
    return MotionArtworkMediaKind.proceduralFallback;
  }

  /// 绑定存储仓库并异步恢复持久化的自定义动态封面映射
  Future<void> restoreFromStore(LocalLibraryStore store) async {
    _store = store;
    if (_restored) return;
    _restored = true;
    try {
      final raw = await store.loadSetting(settingsKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      var loaded = false;
      decoded.forEach((key, value) {
        final binding = MotionArtworkBinding.fromJson(value);
        if (binding != null && !binding.isEmpty) {
          _bindings[key.toString()] = binding;
          loaded = true;
        }
      });
      if (loaded) notifyListeners();
    } catch (_) {}
  }

  /// 检查专辑是否已设置 Tier 2 自定义动态封面
  bool hasCustomBinding(AlbumModel album) =>
      _bindings.containsKey(bindingKey(album.sourceType, album.id));

  /// 解析当前专辑最终生效的动态封面源（Tier 2 用户绑定 > Tier 1 官方/伴生 > Tier 3 全自动活封面）
  ResolvedMotionArtwork resolve(AlbumModel album) {
    // Tier 2：用户手动绑定优先（允许覆盖默认动态封面）
    final custom = _bindings[bindingKey(album.sourceType, album.id)];
    if (custom != null && !custom.isEmpty) {
      if (custom.url != null && custom.url!.isNotEmpty) {
        final kind = classifySource(custom.url);
        if (kind != MotionArtworkMediaKind.proceduralFallback) {
          return ResolvedMotionArtwork(
            kind: kind,
            sourceUrl: custom.url,
            originLabel: '自定义动态封面',
          );
        }
      }
      if (custom.path != null && custom.path!.isNotEmpty) {
        final kind = classifySource(custom.path);
        if (kind != MotionArtworkMediaKind.proceduralFallback) {
          return ResolvedMotionArtwork(
            kind: kind,
            sourcePath: custom.path,
            memoryBytes: custom.memoryBytes,
            originLabel: '自定义动态封面',
          );
        }
      }
      if (custom.memoryBytes != null && custom.memoryBytes!.isNotEmpty) {
        return ResolvedMotionArtwork(
          kind: MotionArtworkMediaKind.animatedImage,
          memoryBytes: custom.memoryBytes,
          originLabel: '自定义动态封面',
        );
      }
    }

    // Tier 1：官方远程（如 Apple Music editorialVideo）或本地伴生视频/动图
    final candidates = [
      (album.motionArtworkUrl, true),
      (album.motionArtworkPath, false),
    ];
    for (final (raw, isUrl) in candidates) {
      if (raw == null || raw.trim().isEmpty) continue;
      final kind = classifySource(raw);
      if (kind != MotionArtworkMediaKind.proceduralFallback) {
        return ResolvedMotionArtwork(
          kind: kind,
          sourceUrl: isUrl ? raw.trim() : null,
          sourcePath: isUrl ? null : raw.trim(),
          originLabel: isUrl ? '官方动态封面' : '伴生动态封面',
        );
      }
    }

    // 兼容：若静态封面路径本身指向 .gif / .webp 动图，直接升级为动图播放
    final artPathKind = classifySource(album.artworkPath);
    if (artPathKind == MotionArtworkMediaKind.animatedImage) {
      final path = album.artworkPath!.trim();
      final isUrl = path.startsWith('http://') || path.startsWith('https://');
      return ResolvedMotionArtwork(
        kind: MotionArtworkMediaKind.animatedImage,
        sourceUrl: isUrl ? path : null,
        sourcePath: isUrl ? null : path,
        originLabel: '动图封面',
      );
    }

    // Tier 3：全自动活封面合成兜底（确保 100% 全部音乐都有呼吸流动封面）
    return const ResolvedMotionArtwork(
      kind: MotionArtworkMediaKind.proceduralFallback,
      originLabel: '智能活封面',
    );
  }

  /// 为指定专辑绑定本地文件路径或网络 URL 动态封面并持久化
  Future<void> bindAlbum({
    required AudioSourceType sourceType,
    required String albumId,
    String? path,
    String? url,
    Uint8List? memoryBytes,
  }) async {
    final key = bindingKey(sourceType, albumId);
    final binding = MotionArtworkBinding(
      path: path?.trim(),
      url: url?.trim(),
      memoryBytes: memoryBytes,
    );
    if (binding.isEmpty) return;
    _bindings[key] = binding;
    await _persist();
    notifyListeners();
  }

  /// 解除专辑的自定义动态封面绑定
  Future<void> clearAlbum({
    required AudioSourceType sourceType,
    required String albumId,
  }) async {
    final removed = _bindings.remove(bindingKey(sourceType, albumId));
    if (removed != null) {
      await _persist();
      notifyListeners();
    }
  }

  /// 调起系统文件选择器选取 `.mp4` / `.webm` / `.mov` / `.gif` / `.webp` 动态封面
  Future<String?> pickAndBindForAlbum(AlbumModel album) async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: '选择动态封面 (MP4 / WebM / MOV / GIF / WebP)',
        type: FileType.custom,
        allowedExtensions: pickerExtensions,
      );
      if (picked == null) return null;
      final path = kIsWeb ? picked.name : (picked.path ?? picked.name);
      final kind = classifySource(path);
      if (kind == MotionArtworkMediaKind.proceduralFallback) {
        return '不支持的文件格式，请选择 MP4 / WebM / MOV / GIF / WebP';
      }
      if (kIsWeb && kind == MotionArtworkMediaKind.video) {
        return 'Web 预览暂不支持本地视频直读，可选择 GIF/WebP 动图或在移动端导入 MP4';
      }
      final bytes = kIsWeb ? await picked.readAsBytes() : null;
      await bindAlbum(
        sourceType: album.sourceType,
        albumId: album.id,
        path: path,
        memoryBytes: (bytes != null && bytes.isNotEmpty) ? bytes : null,
      );
      return '已为《${album.title}》绑定${kind == MotionArtworkMediaKind.video ? "视频" : "动图"}动态封面';
    } catch (e) {
      return '绑定动态封面失败: $e';
    }
  }

  Future<void> _persist() async {
    final store = _store;
    if (store == null) return;
    try {
      final map = <String, Object?>{};
      _bindings.forEach((key, value) {
        final json = value.toJson();
        if (json.isNotEmpty) map[key] = json;
      });
      await store.saveSetting(
        settingsKey,
        map.isEmpty ? null : jsonEncode(map),
      );
    } catch (_) {}
  }
}
