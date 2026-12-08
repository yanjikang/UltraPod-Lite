import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'skin_model.dart';

class UpskinParseResult {
  final SkinModel? skin;
  final String? error;

  const UpskinParseResult.success(this.skin) : error = null;
  const UpskinParseResult.failure(this.error) : skin = null;

  bool get isSuccess => skin != null && error == null;
}

/// `.upskin` (ZIP) 皮肤包解析器：提取 skin.json、机身/转盘贴图纹理与可选自定义字体
class UpskinLoader {
  static const int _maxTotalUncompressedBytes = 32 * 1024 * 1024; // 32 MB 上限

  static Future<UpskinParseResult> parseBytes(
    Uint8List zipBytes, {
    bool registerFont = true,
  }) async {
    if (zipBytes.isEmpty) {
      return const UpskinParseResult.failure('皮肤包内容为空');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes, verify: false);
    } catch (_) {
      return const UpskinParseResult.failure('无法解压 .upskin 文件，请确认为有效的 ZIP 格式');
    }

    final fileEntries = <String, Uint8List>{};
    var totalBytes = 0;

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final normalized = entry.name.replaceAll('\\', '/').trim();
      if (normalized.isEmpty ||
          normalized.startsWith('__MACOSX/') ||
          normalized.contains('../') ||
          normalized.startsWith('/')) {
        continue;
      }

      final content = entry.content;
      totalBytes += content.length;
      if (totalBytes > _maxTotalUncompressedBytes) {
        return const UpskinParseResult.failure('皮肤包解压后体积超出 32MB 安全上限');
      }
      fileEntries[normalized] = Uint8List.fromList(content);
    }

    // 查找 skin.json（支持根路径 skin.json 或单层皮肤目录 <dir>/skin.json）
    String? skinJsonKey;
    for (final key in fileEntries.keys) {
      if (key.toLowerCase() == 'skin.json') {
        skinJsonKey = key;
        break;
      }
    }
    skinJsonKey ??= fileEntries.keys.cast<String?>().firstWhere(
          (k) => k != null && k.toLowerCase().endsWith('/skin.json'),
          orElse: () => null,
        );

    if (skinJsonKey == null) {
      return const UpskinParseResult.failure('皮肤包中缺少必需的 skin.json 配置文件');
    }

    final prefix = skinJsonKey.contains('/')
        ? skinJsonKey.substring(0, skinJsonKey.lastIndexOf('/') + 1)
        : '';

    Map<String, dynamic> jsonMap;
    try {
      final jsonStr = utf8.decode(fileEntries[skinJsonKey]!, allowMalformed: true);
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) {
        return const UpskinParseResult.failure('skin.json 根节点必须为 JSON 对象');
      }
      jsonMap = decoded;
    } catch (_) {
      return const UpskinParseResult.failure('skin.json 语法解析失败');
    }

    final assetsCfg = (jsonMap['assets'] as Map<String, dynamic>?) ?? const {};
    final chassisRel =
        (assetsCfg['chassisBg'] as String?) ?? 'assets/chassis_bg.png';
    final wheelRel = (assetsCfg['wheelBg'] as String?) ?? 'assets/wheel_bg.png';
    final fontRel = (assetsCfg['font'] as String?) ?? 'assets/font.ttf';

    final chassisBytes = _findAsset(fileEntries, prefix, chassisRel);
    final wheelBytes = _findAsset(fileEntries, prefix, wheelRel);
    final fontBytes = _findAsset(fileEntries, prefix, fontRel);

    var model = SkinModel.fromJson(
      jsonMap,
      isBuiltin: false,
      chassisBgBytes: chassisBytes,
      wheelBgBytes: wheelBytes,
    );

    if (fontBytes != null && fontBytes.isNotEmpty) {
      final familyName =
          model.fontFamily == 'sans-serif' ? 'upskin-${model.id}' : model.fontFamily;
      if (registerFont) {
        try {
          final loader = FontLoader(familyName)
            ..addFont(Future.value(ByteData.sublistView(fontBytes)));
          await loader.load();
        } catch (_) {
          // 损坏字体不阻断皮肤颜色与纹理加载
        }
      }
      model = model.copyWith(fontFamily: familyName);
    }

    return UpskinParseResult.success(model);
  }

  static Uint8List? _findAsset(
    Map<String, Uint8List> entries,
    String prefix,
    String relativePath,
  ) {
    final cleanRel = relativePath.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
    final targetLower = '$prefix$cleanRel'.toLowerCase();
    for (final entry in entries.entries) {
      if (entry.key.toLowerCase() == targetLower) {
        return entry.value;
      }
    }
    return null;
  }

  /// 生成一套内存中的复古琥珀金测试 `.upskin` ZIP 包（便于测试与无外部包时快速验证）
  static Uint8List buildSampleAmberUpskinBytes() {
    final skinJson = jsonEncode({
      'id': 'ultrapod-amber-gold',
      'name': '复古琥珀 (Amber .upskin)',
      'version': '1.0.0',
      'author': 'UltraPod Studio',
      'layout': {
        'hardwareModeHideWheel': false,
        'screenCornerRadius': 28,
      },
      'colors': {
        'chassis': '#261C14',
        'chassisHighlight': '#3B2B1E',
        'chassisBorder': '#4E3928',
        'screenBezel': '#120D09',
        'screenBg': '#17120D',
        'statusBarBg': '#221A13',
        'primaryText': '#FDF6EC',
        'secondaryText': '#BFA98E',
        'highlightBg': '#C96A1B',
        'highlightBgBottom': '#8F460B',
        'highlightText': '#FFFFFF',
        'divider': '#33271D',
        'wheelSurface': '#302319',
        'wheelInnerShadow': '#17100B',
        'wheelCenter': '#211811',
        'wheelIcon': '#F3DEC3',
        'accent': '#F59E0B',
      },
      'typography': {
        'fontFamily': 'sans-serif',
        'titleSize': 15,
        'itemSize': 13.5,
      },
    });

    final archive = Archive();
    final jsonBytes = utf8.encode(skinJson);
    archive.addFile(
      ArchiveFile('amber_gold/skin.json', jsonBytes.length, jsonBytes),
    );
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}
