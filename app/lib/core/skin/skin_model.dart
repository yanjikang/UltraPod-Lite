import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'skin_storage_stub.dart'
    if (dart.library.io) 'skin_storage_io.dart' as skin_storage;
import 'upskin_loader.dart';

/// 皮肤颜色与排版 Token 模型，严格禁止业务页面硬编码颜色
class SkinModel {
  final String id;
  final String name;
  final String version;
  final String author;
  final double screenCornerRadius;
  final bool hardwareModeHideWheel;
  final bool isBuiltin;

  final Color chassis;
  final Color chassisHighlight;
  final Color chassisBorder;
  final Color screenBezel;
  final Color screenBg;
  final Color statusBarBg;
  final Color primaryText;
  final Color secondaryText;
  final Color highlightBg;
  final Color highlightBgBottom;
  final Color highlightText;
  final Color divider;
  final Color wheelSurface;
  final Color wheelInnerShadow;
  final Color wheelCenter;
  final Color wheelIcon;
  final Color accent;

  final String fontFamily;
  final double titleSize;
  final double itemSize;

  /// `.upskin` 压缩包中可选携带的机身外壳贴图与转盘底图纹理
  final Uint8List? chassisBgBytes;
  final Uint8List? wheelBgBytes;

  const SkinModel({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.screenCornerRadius,
    required this.hardwareModeHideWheel,
    this.isBuiltin = true,
    required this.chassis,
    required this.chassisHighlight,
    required this.chassisBorder,
    required this.screenBezel,
    required this.screenBg,
    required this.statusBarBg,
    required this.primaryText,
    required this.secondaryText,
    required this.highlightBg,
    required this.highlightBgBottom,
    required this.highlightText,
    required this.divider,
    required this.wheelSurface,
    required this.wheelInnerShadow,
    required this.wheelCenter,
    required this.wheelIcon,
    required this.accent,
    required this.fontFamily,
    required this.titleSize,
    required this.itemSize,
    this.chassisBgBytes,
    this.wheelBgBytes,
  });

  SkinModel copyWith({
    String? fontFamily,
    Uint8List? chassisBgBytes,
    Uint8List? wheelBgBytes,
    bool? isBuiltin,
  }) {
    return SkinModel(
      id: id,
      name: name,
      version: version,
      author: author,
      screenCornerRadius: screenCornerRadius,
      hardwareModeHideWheel: hardwareModeHideWheel,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      chassis: chassis,
      chassisHighlight: chassisHighlight,
      chassisBorder: chassisBorder,
      screenBezel: screenBezel,
      screenBg: screenBg,
      statusBarBg: statusBarBg,
      primaryText: primaryText,
      secondaryText: secondaryText,
      highlightBg: highlightBg,
      highlightBgBottom: highlightBgBottom,
      highlightText: highlightText,
      divider: divider,
      wheelSurface: wheelSurface,
      wheelInnerShadow: wheelInnerShadow,
      wheelCenter: wheelCenter,
      wheelIcon: wheelIcon,
      accent: accent,
      fontFamily: fontFamily ?? this.fontFamily,
      titleSize: titleSize,
      itemSize: itemSize,
      chassisBgBytes: chassisBgBytes ?? this.chassisBgBytes,
      wheelBgBytes: wheelBgBytes ?? this.wheelBgBytes,
    );
  }

  factory SkinModel.fromJson(
    Map<String, dynamic> json, {
    bool isBuiltin = true,
    Uint8List? chassisBgBytes,
    Uint8List? wheelBgBytes,
  }) {
    final layout = (json['layout'] as Map<String, dynamic>?) ?? {};
    final colors = (json['colors'] as Map<String, dynamic>?) ?? {};
    final typo = (json['typography'] as Map<String, dynamic>?) ?? {};

    return SkinModel(
      id: (json['id'] as String?) ?? 'custom-skin',
      name: (json['name'] as String?) ?? '自定义皮肤',
      version: (json['version'] as String?) ?? '1.0.0',
      author: (json['author'] as String?) ?? 'User',
      screenCornerRadius:
          ((layout['screenCornerRadius'] as num?) ?? 10).toDouble(),
      hardwareModeHideWheel:
          (layout['hardwareModeHideWheel'] as bool?) ?? false,
      isBuiltin: isBuiltin,
      chassis: _parseHex(colors['chassis'], const Color(0xFF1A1A1D)),
      chassisHighlight:
          _parseHex(colors['chassisHighlight'], const Color(0xFF2D2D32)),
      chassisBorder:
          _parseHex(colors['chassisBorder'], const Color(0xFF0D0D0F)),
      screenBezel: _parseHex(colors['screenBezel'], const Color(0xFF0B0B0D)),
      screenBg: _parseHex(colors['screenBg'], const Color(0xFF111317)),
      statusBarBg: _parseHex(colors['statusBarBg'], const Color(0xFF1B1E24)),
      primaryText: _parseHex(colors['primaryText'], const Color(0xFFF5F5F7)),
      secondaryText:
          _parseHex(colors['secondaryText'], const Color(0xFF8E8E93)),
      highlightBg: _parseHex(colors['highlightBg'], const Color(0xFF0A84FF)),
      highlightBgBottom:
          _parseHex(colors['highlightBgBottom'], const Color(0xFF005EC4)),
      highlightText:
          _parseHex(colors['highlightText'], const Color(0xFFFFFFFF)),
      divider: _parseHex(colors['divider'], const Color(0xFF262930)),
      wheelSurface: _parseHex(colors['wheelSurface'], const Color(0xFF27272B)),
      wheelInnerShadow:
          _parseHex(colors['wheelInnerShadow'], const Color(0xFF121214)),
      wheelCenter: _parseHex(colors['wheelCenter'], const Color(0xFF18181B)),
      wheelIcon: _parseHex(colors['wheelIcon'], const Color(0xFFB8B8BE)),
      accent: _parseHex(colors['accent'], const Color(0xFF0A84FF)),
      fontFamily: (typo['fontFamily'] as String?) ?? 'sans-serif',
      titleSize: ((typo['titleSize'] as num?) ?? 15).toDouble(),
      itemSize: ((typo['itemSize'] as num?) ?? 13).toDouble(),
      chassisBgBytes: chassisBgBytes,
      wheelBgBytes: wheelBgBytes,
    );
  }

  static Color _parseHex(dynamic value, Color fallback) {
    if (value is! String) return fallback;
    final clean = value.replaceAll('#', '').trim();
    if (clean.length == 6) {
      return Color(int.parse('FF$clean', radix: 16));
    }
    if (clean.length == 8) {
      return Color(int.parse(clean, radix: 16));
    }
    return fallback;
  }

  /// 内置保底曜石黑皮肤（避免异步加载首帧闪烁）
  static const SkinModel fallbackObsidian = SkinModel(
    id: 'ultrapod-obsidian-black',
    name: '曜石黑 (Obsidian Black)',
    version: '1.1.0',
    author: 'UltraPod-Lite',
    screenCornerRadius: 28,
    hardwareModeHideWheel: false,
    isBuiltin: true,
    chassis: Color(0xFF0F1013),
    chassisHighlight: Color(0xFF25262E),
    chassisBorder: Color(0xFF32343E),
    screenBezel: Color(0xFF060708),
    screenBg: Color(0xFF0B0C10),
    statusBarBg: Color(0xFF12141A),
    primaryText: Color(0xFFF7F8FA),
    secondaryText: Color(0xFF8E93A0),
    highlightBg: Color(0xFFE12D48),
    highlightBgBottom: Color(0xFF9E142C),
    highlightText: Color(0xFFFFFFFF),
    divider: Color(0xFF21242E),
    wheelSurface: Color(0xFF23252C),
    wheelInnerShadow: Color(0xFF0D0E12),
    wheelCenter: Color(0xFF181A20),
    wheelIcon: Color(0xFFF0F2F5),
    accent: Color(0xFFFF5630),
    fontFamily: 'sans-serif',
    titleSize: 15,
    itemSize: 13.5,
  );
}

/// 皮肤管理器：负责加载预装皮肤、动态导入 `.upskin` (ZIP) 包及持久化
class SkinController extends ChangeNotifier {
  static const String darkBuiltinSkinId = 'ultrapod-obsidian-black';
  static const String lightBuiltinSkinId = 'ultrapod-classic-white';

  final List<SkinModel> _skins = [SkinModel.fallbackObsidian];
  int _activeIndex = 0;
  String? _preferredSkinId = lightBuiltinSkinId;
  bool _followSystemAppearance = false;
  Brightness _systemBrightness = Brightness.light;
  bool _hardwareFullScreenMode = false;
  String? _lastImportMessage;

  List<SkinModel> get skins => List.unmodifiable(_skins);
  SkinModel get current => _skins[_activeIndex.clamp(0, _skins.length - 1)];
  bool get followSystemAppearance => _followSystemAppearance;
  Brightness get systemBrightness => _systemBrightness;
  bool get hardwareFullScreenMode => _hardwareFullScreenMode;
  String? get lastImportMessage => _lastImportMessage;

  Future<void> loadBuiltinSkins({bool loadPersisted = true}) async {
    const paths = [
      'assets/skins/classic_white/skin.json',
      'assets/skins/obsidian_black/skin.json',
    ];
    final loaded = <SkinModel>[];
    for (final path in paths) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        loaded.add(SkinModel.fromJson(decoded, isBuiltin: true));
      } catch (_) {
        // 忽略单个损坏资源，保证保底皮肤可用
      }
    }
    if (loaded.isNotEmpty) {
      _skins
        ..clear()
        ..addAll(loaded);
      _activeIndex = 0;
    }

    if (loadPersisted) {
      final persistedPackages = await skin_storage.loadPersistedUpskinFiles();
      for (final pkgBytes in persistedPackages) {
        final res = await UpskinLoader.parseBytes(pkgBytes);
        if (res.isSuccess && res.skin != null) {
          _upsertSkin(res.skin!, activate: false);
        }
      }
    }
    if (_followSystemAppearance) {
      _applySystemAppearanceLocked();
    } else if (_preferredSkinId != null) {
      final idx = _skins.indexWhere((s) => s.id == _preferredSkinId);
      if (idx >= 0) {
        _activeIndex = idx;
      }
    }
    notifyListeners();
  }

  bool _applySystemAppearanceLocked() {
    final targetId = _systemBrightness == Brightness.light
        ? lightBuiltinSkinId
        : darkBuiltinSkinId;
    var idx = _skins.indexWhere((s) => s.id == targetId);
    if (idx < 0) {
      final wantLight = _systemBrightness == Brightness.light;
      idx = _skins.indexWhere(
        (s) => (s.screenBg.computeLuminance() > 0.5) == wantLight,
      );
    }
    if (idx >= 0 && idx != _activeIndex) {
      _activeIndex = idx;
      _preferredSkinId = _skins[idx].id;
      return true;
    }
    return false;
  }

  /// 开启或关闭「跟随系统外观（浅色自动经典白 / 深色自动曜石黑）」
  void setFollowSystemAppearance(bool enabled) {
    final changedFlag = _followSystemAppearance != enabled;
    _followSystemAppearance = enabled;
    final changedSkin = enabled ? _applySystemAppearanceLocked() : false;
    if (changedFlag || changedSkin) {
      notifyListeners();
    }
  }

  void toggleFollowSystemAppearance() =>
      setFollowSystemAppearance(!_followSystemAppearance);

  /// 响应系统明暗外观实时切换（iOS / Android / 桌面系统深浅色变化）
  void updateSystemBrightness(Brightness brightness) {
    if (_systemBrightness == brightness && !_followSystemAppearance) return;
    _systemBrightness = brightness;
    if (_followSystemAppearance && _applySystemAppearanceLocked()) {
      notifyListeners();
    }
  }

  void selectSkin(int index) {
    if (index >= 0 && index < _skins.length) {
      final changed = index != _activeIndex || _followSystemAppearance;
      _followSystemAppearance = false;
      _activeIndex = index;
      _preferredSkinId = _skins[index].id;
      if (changed) {
        notifyListeners();
      }
    }
  }

  /// 按皮肤 ID 恢复已持久化的选中皮肤（即便内置/外置皮肤仍在异步加载中也会记住偏好）
  bool selectSkinById(String skinId) {
    final trimmed = skinId.trim();
    if (trimmed.isEmpty) return false;
    _preferredSkinId = trimmed;
    final idx = _skins.indexWhere((s) => s.id == trimmed);
    if (idx >= 0 && idx != _activeIndex) {
      _activeIndex = idx;
      notifyListeners();
      return true;
    }
    return idx >= 0;
  }

  void setHardwareMode(bool enabled) {
    if (_hardwareFullScreenMode != enabled) {
      _hardwareFullScreenMode = enabled;
      notifyListeners();
    }
  }

  void toggleHardwareMode() {
    _hardwareFullScreenMode = !_hardwareFullScreenMode;
    notifyListeners();
  }

  /// 解析并导入 `.upskin` (ZIP) 二进制内容，成功返回 null，失败返回中文错误信息
  Future<String?> importUpskinBytes(
    Uint8List zipBytes, {
    bool persist = true,
    bool registerFont = true,
  }) async {
    final parsed = await UpskinLoader.parseBytes(
      zipBytes,
      registerFont: registerFont,
    );
    if (!parsed.isSuccess || parsed.skin == null) {
      _lastImportMessage = parsed.error ?? '导入 .upskin 失败';
      notifyListeners();
      return _lastImportMessage;
    }

    final model = parsed.skin!;
    _upsertSkin(model, activate: true);
    if (persist) {
      await skin_storage.persistUpskinFile(model.id, zipBytes);
    }
    _lastImportMessage = '已导入皮肤：${model.name}';
    notifyListeners();
    return null;
  }

  /// 调起系统文件选择器导入本地 `.upskin` 或 `.zip` 皮肤包
  Future<String?> pickAndImportUpskinFile() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: '选择 UltraPod-Lite 皮肤包 (.upskin / .zip)',
        type: FileType.custom,
        allowedExtensions: const ['upskin', 'zip'],
      );
      if (picked == null) {
        return null; // 用户取消选择
      }
      Uint8List? bytes = await picked.readAsBytes();
      if (bytes.isEmpty && picked.path != null) {
        bytes = await skin_storage.readLocalFileBytes(picked.path!);
      }
      if (bytes == null || bytes.isEmpty) {
        _lastImportMessage = '无法读取所选皮肤包文件';
        notifyListeners();
        return _lastImportMessage;
      }
      return await importUpskinBytes(bytes, persist: true);
    } catch (e) {
      _lastImportMessage = '打开文件选择器失败: $e';
      notifyListeners();
      return _lastImportMessage;
    }
  }

  /// 一键导入内置打包的测试 `.upskin` 皮肤包（用于快捷验证 `.upskin` 解压与切换流程）
  Future<String?> importSampleUpskin({bool persist = false}) {
    final sampleBytes = UpskinLoader.buildSampleAmberUpskinBytes();
    return importUpskinBytes(sampleBytes, persist: persist);
  }

  /// 移除非内置的自定义皮肤
  Future<void> removeCustomSkin(String skinId) async {
    final idx = _skins.indexWhere((s) => s.id == skinId && !s.isBuiltin);
    if (idx < 0) return;
    _skins.removeAt(idx);
    if (_activeIndex >= _skins.length) {
      _activeIndex = 0;
    }
    await skin_storage.deletePersistedUpskinFile(skinId);
    _lastImportMessage = '已移除自定义皮肤';
    notifyListeners();
  }

  /// 支持用户在网页/客户端粘贴自定义 skin.json 进行热预览
  String? importCustomJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final model = SkinModel.fromJson(decoded, isBuiltin: false);
      _upsertSkin(model, activate: true);
      _lastImportMessage = '已应用 JSON 皮肤：${model.name}';
      notifyListeners();
      return null;
    } catch (e) {
      return 'JSON 格式无效: $e';
    }
  }

  void _upsertSkin(SkinModel model, {required bool activate}) {
    final existingIdx = _skins.indexWhere((s) => s.id == model.id);
    if (existingIdx >= 0) {
      _skins[existingIdx] = model;
      if (activate) {
        _activeIndex = existingIdx;
        _preferredSkinId = model.id;
      }
    } else {
      _skins.add(model);
      if (activate) {
        _activeIndex = _skins.length - 1;
        _preferredSkinId = model.id;
      }
    }
  }
}
