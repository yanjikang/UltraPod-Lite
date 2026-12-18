import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import '../models/audio_models.dart';
import 'artwork_disk_store_stub.dart'
    if (dart.library.io) 'artwork_disk_store_io.dart' as disk_store;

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
    _currentMemoryBytes = 0;
  }

  Future<void> clearAllCache() async {
    clearMemoryCache();
    await disk_store.clearDiskArtworkCache(customCacheDir: customDiskDir);
  }
}
