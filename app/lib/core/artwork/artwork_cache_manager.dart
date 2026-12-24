import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart' show HSLColor;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import '../models/audio_models.dart';
import 'artwork_disk_store_stub.dart'
    if (dart.library.io) 'artwork_disk_store_io.dart' as disk_store;

/// 从真实专辑封面像素提取的三色流体色板（主色 / 互补副色 / 柔光点缀色）
class CoverFluidPalette {
  final ui.Color primary;
  final ui.Color secondary;
  final ui.Color accent;

  const CoverFluidPalette({
    required this.primary,
    required this.secondary,
    required this.accent,
  });

  factory CoverFluidPalette.fromAlbum(AlbumModel album) {
    final p = album.coverPrimary;
    final s = album.coverSecondary;
    final a = ui.Color.lerp(p, s, 0.52) ?? p;
    return CoverFluidPalette(primary: p, secondary: s, accent: a);
  }

  static CoverFluidPalette lerp(
    CoverFluidPalette a,
    CoverFluidPalette b,
    double t,
  ) {
    return CoverFluidPalette(
      primary: ui.Color.lerp(a.primary, b.primary, t) ?? b.primary,
      secondary: ui.Color.lerp(a.secondary, b.secondary, t) ?? b.secondary,
      accent: ui.Color.lerp(a.accent, b.accent, t) ?? b.accent,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoverFluidPalette &&
          primary == other.primary &&
          secondary == other.secondary &&
          accent == other.accent;

  @override
  int get hashCode => Object.hash(primary, secondary, accent);
}

/// 专辑封面三级缓存管理器（L1 内存 LRU + L2 本地磁盘 + L3 并发限流网络懒加载）
class ArtworkCacheManager {
  static final ArtworkCacheManager instance = ArtworkCacheManager();

  final int maxMemoryEntries;
  final int maxMemoryBytes;
  final int maxConcurrentLoads;
  final String? customDiskDir;
  http.Client? _httpClient;

  // L1 内存 LRU（按访问顺序排列：尾部为最新访问，头部为最久未访问）
  final LinkedHashMap<String, Uint8List> _memoryLru =
      LinkedHashMap<String, Uint8List>();
  int _currentMemoryBytes = 0;

  // 在途请求合并去重与并发限流队列
  final Map<String, Future<Uint8List?>> _inFlight = {};
  final Queue<Completer<void>> _waitQueue = Queue<Completer<void>>();
  int _activeNetworkCount = 0;

  // 真实封面像素提取的三色流体色板缓存（LRU 上限 128）
  final LinkedHashMap<String, CoverFluidPalette> _paletteCache =
      LinkedHashMap<String, CoverFluidPalette>();
  final Map<String, Future<CoverFluidPalette>> _paletteInFlight = {};

  // 统计指标（便于性能验证与单元测试断言）
  int memoryHits = 0;
  int diskHits = 0;
  int networkFetches = 0;

  ArtworkCacheManager({
    this.maxMemoryEntries = 96,
    this.maxMemoryBytes = 24 * 1024 * 1024,
    this.maxConcurrentLoads = 4,
    this.customDiskDir,
    http.Client? httpClient,
  }) {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  int get memoryEntryCount => _memoryLru.length;
  int get currentMemoryBytes => _currentMemoryBytes;

  /// 为专辑生成稳定的三级缓存键
  static String? cacheKeyForAlbum(AlbumModel album) {
    if (album.artworkBytes != null && album.artworkBytes!.isNotEmpty) {
      return 'mem:${album.sourceType.name}:${album.id}';
    }
    final path = album.artworkPath?.trim();
    if (path != null && path.isNotEmpty) {
      return path;
    }
    return null;
  }

  /// L1 同步快速查询（命中时零异步帧闪烁，直接用于首帧渲染）
  Uint8List? peekMemoryForAlbum(AlbumModel album) {
    if (album.artworkBytes != null && album.artworkBytes!.isNotEmpty) {
      return album.artworkBytes;
    }
    final key = album.artworkPath?.trim();
    if (key == null || key.isEmpty) return null;
    return getFromMemory(key);
  }

  /// 从 L1 内存读取并刷新 LRU 访问顺序
  Uint8List? getFromMemory(String key) {
    final existing = _memoryLru.remove(key);
    if (existing == null) return null;
    _memoryLru[key] = existing;
    memoryHits++;
    return existing;
  }

  /// 写入 L1 内存并执行容量与字节上限淘汰
  void putInMemory(String key, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxMemoryBytes) return;
    final old = _memoryLru.remove(key);
    if (old != null) {
      _currentMemoryBytes -= old.length;
    }
    _memoryLru[key] = bytes;
    _currentMemoryBytes += bytes.length;

    while (_memoryLru.length > maxMemoryEntries ||
        _currentMemoryBytes > maxMemoryBytes) {
      if (_memoryLru.isEmpty) break;
      final oldestKey = _memoryLru.keys.first;
      final evicted = _memoryLru.remove(oldestKey);
      if (evicted != null) {
        _currentMemoryBytes -= evicted.length;
      }
    }
  }

  /// 完整三级缓存解析：L1 内存 -> L2 本地磁盘 -> L3 网络懒加载
  Future<Uint8List?> resolveAlbumArtwork(AlbumModel album) async {
    if (album.artworkBytes != null && album.artworkBytes!.isNotEmpty) {
      return album.artworkBytes;
    }
    final path = album.artworkPath?.trim();
    if (path == null || path.isEmpty) return null;
    return resolveByPath(path);
  }

  Future<Uint8List?> resolveByPath(String pathOrUrl) async {
    final key = pathOrUrl.trim();
    if (key.isEmpty) return null;

    // 1. L1 内存 LRU
    final mem = getFromMemory(key);
    if (mem != null) return mem;

    // 合并并发相同 Key 的请求
    final existingFlight = _inFlight[key];
    if (existingFlight != null) return existingFlight;

    final future = _loadThroughDiskAndNetwork(key);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<Uint8List?> _loadThroughDiskAndNetwork(String key) async {
    final isRemote =
        key.startsWith('http://') || key.startsWith('https://');

    if (!isRemote) {
      if (key.startsWith('asset:')) {
        try {
          final assetPath = key.substring('asset:'.length).trim();
          final byteData = await rootBundle.load(assetPath);
          final data = byteData.buffer.asUint8List(
            byteData.offsetInBytes,
            byteData.lengthInBytes,
          );
          if (data.isNotEmpty) {
            putInMemory(key, data);
            return data;
          }
        } catch (_) {}
        return null;
      }
      if (key.startsWith('data:')) {
        try {
          final data = UriData.parse(key).contentAsBytes();
          if (data.isNotEmpty) {
            putInMemory(key, data);
            return data;
          }
        } catch (_) {}
        return null;
      }
      final localBytes = await disk_store.readLocalArtworkFile(key);
      if (localBytes != null && localBytes.isNotEmpty) {
        diskHits++;
        putInMemory(key, localBytes);
        return localBytes;
      }
      return null;
    }

    // 2. L2 本地磁盘缓存
    final fileName = '${md5.convert(utf8.encode(key))}.img';
    final diskBytes = await disk_store.readCachedArtworkFromDisk(
      fileName,
      customCacheDir: customDiskDir,
    );
    if (diskBytes != null && diskBytes.isNotEmpty) {
      diskHits++;
      putInMemory(key, diskBytes);
      return diskBytes;
    }

    // 3. L3 并发限流网络懒加载
    await _acquireSlot();
    try {
      networkFetches++;
      final resp = await _client
          .get(Uri.parse(key))
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 &&
          resp.statusCode < 300 &&
          resp.bodyBytes.isNotEmpty) {
        final downloaded = resp.bodyBytes;
        putInMemory(key, downloaded);
        await disk_store.writeCachedArtworkToDisk(
          fileName,
          downloaded,
          customCacheDir: customDiskDir,
        );
        return downloaded;
      }
    } catch (_) {
      // 网络失败静默回退到皮肤渐变封面占位，避免滑动报错卡顿
    } finally {
      _releaseSlot();
    }
    return null;
  }

  Future<void> _acquireSlot() async {
    if (_activeNetworkCount < maxConcurrentLoads) {
      _activeNetworkCount++;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.addLast(completer);
    await completer.future;
  }

  void _releaseSlot() {
    if (_waitQueue.isNotEmpty) {
      final next = _waitQueue.removeFirst();
      next.complete();
    } else {
      if (_activeNetworkCount > 0) {
        _activeNetworkCount--;
      }
    }
  }

  void clearMemoryCache() {
    _memoryLru.clear();
    _paletteCache.clear();
    _currentMemoryBytes = 0;
  }

  /// 同步读取已提取的封面流体色板（未提取时优雅回退专辑默认色板，零首帧闪烁）
  CoverFluidPalette peekPaletteForAlbum(AlbumModel album) {
    final key = cacheKeyForAlbum(album);
    if (key != null) {
      final cached = _paletteCache.remove(key);
      if (cached != null) {
        _paletteCache[key] = cached;
        return cached;
      }
    }
    return CoverFluidPalette.fromAlbum(album);
  }

  void _putPalette(String key, CoverFluidPalette palette) {
    _paletteCache.remove(key);
    _paletteCache[key] = palette;
    while (_paletteCache.length > 128) {
      _paletteCache.remove(_paletteCache.keys.first);
    }
  }

  /// 异步解码缩放至 24×24 像素并提取专辑封面的真实流体三色板（带并发去重与 L1 缓存）
  Future<CoverFluidPalette> resolvePaletteForAlbum(AlbumModel album) async {
    final fallback = CoverFluidPalette.fromAlbum(album);
    final key = cacheKeyForAlbum(album);
    if (key == null) return fallback;

    final cached = _paletteCache.remove(key);
    if (cached != null) {
      _paletteCache[key] = cached;
      return cached;
    }

    final existing = _paletteInFlight[key];
    if (existing != null) return existing;

    final future = () async {
      final bytes = await resolveAlbumArtwork(album);
      if (bytes == null || bytes.isEmpty) return fallback;
      final extracted = await extractPaletteFromImageBytes(
        bytes,
        fallback: fallback,
      );
      _putPalette(key, extracted);
      return extracted;
    }();
    _paletteInFlight[key] = future;
    try {
      return await future;
    } finally {
      _paletteInFlight.remove(key);
    }
  }

  /// 使用 Flutter 原生 `dart:ui` 编解码器采样缩略像素并提取流体三色板（零第三方依赖）
  static Future<CoverFluidPalette> extractPaletteFromImageBytes(
    Uint8List imageBytes, {
    required CoverFluidPalette fallback,
  }) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        imageBytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return fallback;
      return extractPaletteFromRgba(
        byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
        fallback: fallback,
      );
    } catch (_) {
      return fallback;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// 纯 Dart RGBA 像素 12 色相分桶聚类，输出和谐通透的主/副/点缀流体三色
  static CoverFluidPalette extractPaletteFromRgba(
    Uint8List rgba, {
    required CoverFluidPalette fallback,
  }) {
    if (rgba.length < 4) return fallback;
    const binCount = 12;
    final binWeight = List<double>.filled(binCount, 0.0);
    final binR = List<double>.filled(binCount, 0.0);
    final binG = List<double>.filled(binCount, 0.0);
    final binB = List<double>.filled(binCount, 0.0);

    double neutralW = 0.0;
    double neutralR = 0.0;
    double neutralG = 0.0;
    double neutralB = 0.0;

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 160) continue;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final hsl = HSLColor.fromColor(ui.Color.fromARGB(255, r, g, b));
      final l = hsl.lightness;
      final s = hsl.saturation;
      // 跳过极暗纯黑与刺眼纯白边缘，保证流体色彩通透不发脏
      if (l < 0.07 || l > 0.94) continue;

      final lightnessScore = 1.0 - ((l - 0.50).abs() * 1.35).clamp(0.0, 0.78);
      if (s < 0.14) {
        final w = 0.20 * lightnessScore;
        neutralW += w;
        neutralR += r * w;
        neutralG += g * w;
        neutralB += b * w;
        continue;
      }

      final bin = ((hsl.hue % 360.0) / 30.0).floor().clamp(0, binCount - 1);
      final w = (0.30 + s * 1.85) * lightnessScore;
      binWeight[bin] += w;
      binR[bin] += r * w;
      binG[bin] += g * w;
      binB[bin] += b * w;
    }

    final ranked = <int>[
      for (var i = 0; i < binCount; i++)
        if (binWeight[i] > 0) i,
    ]..sort((a, b) => binWeight[b].compareTo(binWeight[a]));

    ui.Color tuneFluidColor(
      ui.Color raw, {
      double minSat = 0.34,
      double maxSat = 0.86,
      double minLight = 0.32,
      double maxLight = 0.66,
    }) {
      final hsl = HSLColor.fromColor(raw);
      return hsl
          .withSaturation(hsl.saturation.clamp(minSat, maxSat))
          .withLightness(hsl.lightness.clamp(minLight, maxLight))
          .toColor();
    }

    ui.Color binToColor(int idx) {
      final w = binWeight[idx];
      return ui.Color.fromARGB(
        255,
        (binR[idx] / w).round().clamp(0, 255),
        (binG[idx] / w).round().clamp(0, 255),
        (binB[idx] / w).round().clamp(0, 255),
      );
    }

    if (ranked.isEmpty) {
      if (neutralW > 0) {
        final avg = ui.Color.fromARGB(
          255,
          (neutralR / neutralW).round().clamp(0, 255),
          (neutralG / neutralW).round().clamp(0, 255),
          (neutralB / neutralW).round().clamp(0, 255),
        );
        final hsl = HSLColor.fromColor(avg);
        final p = hsl
            .withSaturation(math.max(hsl.saturation, 0.14))
            .withLightness(hsl.lightness.clamp(0.32, 0.62))
            .toColor();
        final s = hsl
            .withHue((hsl.hue + 28.0) % 360.0)
            .withSaturation(math.max(hsl.saturation, 0.18))
            .withLightness((hsl.lightness + 0.14).clamp(0.38, 0.74))
            .toColor();
        return CoverFluidPalette(
          primary: p,
          secondary: s,
          accent: ui.Color.lerp(p, const ui.Color(0xFFFFFFFF), 0.25) ?? s,
        );
      }
      return fallback;
    }

    int cyclicDist(int a, int b) {
      final d = (a - b).abs();
      return math.min(d, binCount - d);
    }

    final primaryBin = ranked.first;
    final primary = tuneFluidColor(binToColor(primaryBin));

    int? secondaryBin;
    for (final b in ranked.skip(1)) {
      if (cyclicDist(b, primaryBin) >= 2 &&
          binWeight[b] >= binWeight[primaryBin] * 0.14) {
        secondaryBin = b;
        break;
      }
    }
    final ui.Color secondary;
    if (secondaryBin != null) {
      secondary = tuneFluidColor(
        binToColor(secondaryBin),
        minSat: 0.30,
        maxSat: 0.82,
        minLight: 0.36,
        maxLight: 0.72,
      );
    } else {
      final pHsl = HSLColor.fromColor(primary);
      secondary = pHsl
          .withHue((pHsl.hue + 38.0) % 360.0)
          .withLightness((pHsl.lightness + 0.12).clamp(0.38, 0.74))
          .toColor();
    }

    int? accentBin;
    for (final b in ranked.skip(1)) {
      if (b != secondaryBin &&
          cyclicDist(b, primaryBin) >= 1 &&
          binWeight[b] >= binWeight[primaryBin] * 0.10) {
        accentBin = b;
        break;
      }
    }
    final ui.Color accent;
    if (accentBin != null) {
      accent = tuneFluidColor(
        binToColor(accentBin),
        minSat: 0.36,
        maxSat: 0.88,
        minLight: 0.44,
        maxLight: 0.76,
      );
    } else {
      final pHsl = HSLColor.fromColor(primary);
      accent = pHsl
          .withHue((pHsl.hue - 32.0 + 360.0) % 360.0)
          .withLightness((pHsl.lightness + 0.16).clamp(0.46, 0.78))
          .toColor();
    }

    return CoverFluidPalette(
      primary: primary,
      secondary: secondary,
      accent: accent,
    );
  }

  Future<void> clearAllCache() async {
    clearMemoryCache();
    await disk_store.clearDiskArtworkCache(customCacheDir: customDiskDir);
  }
}
