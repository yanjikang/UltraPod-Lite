import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 皮肤颜色与排版 Token 模型，严格禁止业务页面硬编码颜色
class SkinModel {
  final String id;
  final String name;
  final String version;
  final String author;
  final double screenCornerRadius;
  final bool hardwareModeHideWheel;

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

  const SkinModel({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.screenCornerRadius,
    required this.hardwareModeHideWheel,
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
  });

  factory SkinModel.fromJson(Map<String, dynamic> json) {
    final layout = (json['layout'] as Map<String, dynamic>?) ?? {};
    final colors = (json['colors'] as Map<String, dynamic>?) ?? {};
    final typo = (json['typography'] as Map<String, dynamic>?) ?? {};

    return SkinModel(
      id: (json['id'] as String?) ?? 'custom-skin',
      name: (json['name'] as String?) ?? '自定义皮肤',
      version: (json['version'] as String?) ?? '1.0.0',
      author: (json['author'] as String?) ?? 'User',
      screenCornerRadius: ((layout['screenCornerRadius'] as num?) ?? 10).toDouble(),
      hardwareModeHideWheel: (layout['hardwareModeHideWheel'] as bool?) ?? false,
      chassis: _parseHex(colors['chassis'], const Color(0xFF1A1A1D)),
      chassisHighlight: _parseHex(colors['chassisHighlight'], const Color(0xFF2D2D32)),
      chassisBorder: _parseHex(colors['chassisBorder'], const Color(0xFF0D0D0F)),
      screenBezel: _parseHex(colors['screenBezel'], const Color(0xFF0B0B0D)),
      screenBg: _parseHex(colors['screenBg'], const Color(0xFF111317)),
      statusBarBg: _parseHex(colors['statusBarBg'], const Color(0xFF1B1E24)),
      primaryText: _parseHex(colors['primaryText'], const Color(0xFFF5F5F7)),
      secondaryText: _parseHex(colors['secondaryText'], const Color(0xFF8E8E93)),
      highlightBg: _parseHex(colors['highlightBg'], const Color(0xFF0A84FF)),
      highlightBgBottom: _parseHex(colors['highlightBgBottom'], const Color(0xFF005EC4)),
      highlightText: _parseHex(colors['highlightText'], const Color(0xFFFFFFFF)),
      divider: _parseHex(colors['divider'], const Color(0xFF262930)),
      wheelSurface: _parseHex(colors['wheelSurface'], const Color(0xFF27272B)),
      wheelInnerShadow: _parseHex(colors['wheelInnerShadow'], const Color(0xFF121214)),
      wheelCenter: _parseHex(colors['wheelCenter'], const Color(0xFF18181B)),
      wheelIcon: _parseHex(colors['wheelIcon'], const Color(0xFFB8B8BE)),
      accent: _parseHex(colors['accent'], const Color(0xFF0A84FF)),
      fontFamily: (typo['fontFamily'] as String?) ?? 'sans-serif',
      titleSize: ((typo['titleSize'] as num?) ?? 15).toDouble(),
      itemSize: ((typo['itemSize'] as num?) ?? 13).toDouble(),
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
    chassis: Color(0xFF141416),
    chassisHighlight: Color(0xFF232328),
    chassisBorder: Color(0xFF2C2C32),
    screenBezel: Color(0xFF0A0A0C),
    screenBg: Color(0xFF0D0E11),
    statusBarBg: Color(0xFF141519),
    primaryText: Color(0xFFF5F5F7),
    secondaryText: Color(0xFF98989E),
    highlightBg: Color(0xFFA81D34),
    highlightBgBottom: Color(0xFF741021),
    highlightText: Color(0xFFFFFFFF),
    divider: Color(0xFF23252C),
    wheelSurface: Color(0xFF232327),
    wheelInnerShadow: Color(0xFF111113),
    wheelCenter: Color(0xFF19191D),
    wheelIcon: Color(0xFFEDEDEF),
    accent: Color(0xFFFF5A36),
    fontFamily: 'sans-serif',
    titleSize: 15,
    itemSize: 13.5,
  );
}

/// 皮肤管理器：负责加载预装皮肤与动态导入自定义 skin.json
class SkinController extends ChangeNotifier {
  final List<SkinModel> _skins = [SkinModel.fallbackObsidian];
  int _activeIndex = 0;
  bool _hardwareFullScreenMode = false;

  List<SkinModel> get skins => List.unmodifiable(_skins);
  SkinModel get current => _skins[_activeIndex];
  bool get hardwareFullScreenMode => _hardwareFullScreenMode;

  Future<void> loadBuiltinSkins() async {
    const paths = [
      'assets/skins/obsidian_black/skin.json',
      'assets/skins/classic_white/skin.json',
    ];
    final loaded = <SkinModel>[];
    for (final path in paths) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        loaded.add(SkinModel.fromJson(decoded));
      } catch (_) {
        // 忽略单个损坏资源，保证保底皮肤可用
      }
    }
    if (loaded.isNotEmpty) {
      _skins
        ..clear()
        ..addAll(loaded);
      _activeIndex = 0;
      notifyListeners();
    }
  }

  void selectSkin(int index) {
    if (index >= 0 && index < _skins.length && index != _activeIndex) {
      _activeIndex = index;
      notifyListeners();
    }
  }

  void toggleHardwareMode() {
    _hardwareFullScreenMode = !_hardwareFullScreenMode;
    notifyListeners();
  }

  /// 支持用户在网页/客户端粘贴自定义 skin.json 进行热预览
  String? importCustomJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final model = SkinModel.fromJson(decoded);
      final existingIdx = _skins.indexWhere((s) => s.id == model.id);
      if (existingIdx >= 0) {
        _skins[existingIdx] = model;
        _activeIndex = existingIdx;
      } else {
        _skins.add(model);
        _activeIndex = _skins.length - 1;
      }
      notifyListeners();
      return null;
    } catch (e) {
      return 'JSON 格式解析失败: $e';
    }
  }
}
