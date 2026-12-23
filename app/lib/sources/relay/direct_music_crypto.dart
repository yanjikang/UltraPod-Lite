import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 纯 Dart 网易云 weapi（双层 AES-128-CBC + RSA）与 QQ 音乐 zza 签名工具。
/// 零额外第三方依赖，iOS / Android / Desktop / RK3566 全端统一。
class DirectMusicCrypto {
  static const String _neteasePresetKey = '0CoJUm6Qyw8W8jud';
  static const String _neteaseIv = '0102030405060708';
  static final BigInt _neteaseRsaExponent = BigInt.from(65537);
  static final BigInt _neteaseRsaModulus = BigInt.parse(
    '00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa'
    '76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46'
    'bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7',
    radix: 16,
  );

  static const String _qqSignNonce = 'CJBPACrRuNy7';
  static const String _qqSignPrefix = 'zza';
  static const String _qqSignAlphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  static const String _keyAlphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  static final Random _rng = Random.secure();

  // FIPS-197 AES S-Box
  static const List<int> _sbox = <int>[
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _rcon = <int>[
    0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
  ];

  static int _xtime(int x) => ((x << 1) ^ (((x & 0x80) != 0) ? 0x1b : 0)) & 0xff;

  static Uint8List _expandKey128(Uint8List key) {
    assert(key.length == 16);
    final expanded = Uint8List(176);
    expanded.setRange(0, 16, key);
    var offset = 16;
    var rconIdx = 0;
    final temp = Uint8List(4);
    while (offset < 176) {
      temp[0] = expanded[offset - 4];
      temp[1] = expanded[offset - 3];
      temp[2] = expanded[offset - 2];
      temp[3] = expanded[offset - 1];
      if (offset % 16 == 0) {
        final t0 = temp[0];
        temp[0] = _sbox[temp[1]] ^ _rcon[rconIdx++];
        temp[1] = _sbox[temp[2]];
        temp[2] = _sbox[temp[3]];
        temp[3] = _sbox[t0];
      }
      for (var i = 0; i < 4; i++) {
        expanded[offset + i] = expanded[offset - 16 + i] ^ temp[i];
      }
      offset += 4;
    }
    return expanded;
  }

  static void _addRoundKey(Uint8List state, Uint8List roundKeys, int round) {
    final base = round * 16;
    for (var i = 0; i < 16; i++) {
      state[i] ^= roundKeys[base + i];
    }
  }

  static void _subBytes(Uint8List state) {
    for (var i = 0; i < 16; i++) {
      state[i] = _sbox[state[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    // Row 1: shift left by 1
    var t = s[1];
    s[1] = s[5];
    s[5] = s[9];
    s[9] = s[13];
    s[13] = t;
    // Row 2: shift left by 2
    t = s[2];
    s[2] = s[10];
    s[10] = t;
    t = s[6];
    s[6] = s[14];
    s[14] = t;
    // Row 3: shift left by 3 (right by 1)
    t = s[15];
    s[15] = s[11];
    s[11] = s[7];
    s[7] = s[3];
    s[3] = t;
  }

  static void _mixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = s[i];
      final a1 = s[i + 1];
      final a2 = s[i + 2];
      final a3 = s[i + 3];
      final t = a0 ^ a1 ^ a2 ^ a3;
      s[i] = a0 ^ t ^ _xtime(a0 ^ a1);
      s[i + 1] = a1 ^ t ^ _xtime(a1 ^ a2);
      s[i + 2] = a2 ^ t ^ _xtime(a2 ^ a3);
      s[i + 3] = a3 ^ t ^ _xtime(a3 ^ a0);
    }
  }

  static void _encryptBlock128(Uint8List block, Uint8List roundKeys) {
    _addRoundKey(block, roundKeys, 0);
    for (var round = 1; round <= 9; round++) {
      _subBytes(block);
      _shiftRows(block);
      _mixColumns(block);
      _addRoundKey(block, roundKeys, round);
    }
    _subBytes(block);
    _shiftRows(block);
    _addRoundKey(block, roundKeys, 10);
  }

  /// AES-128-CBC (PKCS#7) 加密并输出 Base64
  static String aes128CbcBase64(String text, String keyStr, String ivStr) {
    final plain = utf8.encode(text);
    final key = Uint8List.fromList(utf8.encode(keyStr));
    final iv = Uint8List.fromList(utf8.encode(ivStr));
    if (key.length != 16 || iv.length != 16) {
      throw ArgumentError('AES-128-CBC requires 16-byte key and IV');
    }
    final roundKeys = _expandKey128(key);
    final padLen = 16 - (plain.length % 16);
    final totalLen = plain.length + padLen;
    final out = Uint8List(totalLen);
    final prev = Uint8List.fromList(iv);
    final block = Uint8List(16);

    for (var offset = 0; offset < totalLen; offset += 16) {
      for (var i = 0; i < 16; i++) {
        final idx = offset + i;
        final b = idx < plain.length ? plain[idx] : padLen;
        block[i] = b ^ prev[i];
      }
      _encryptBlock128(block, roundKeys);
      out.setRange(offset, offset + 16, block);
      prev.setRange(0, 16, block);
    }
    return base64.encode(out);
  }

  static String randomSecretKey([int length = 16]) {
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(_keyAlphabet[_rng.nextInt(_keyAlphabet.length)]);
    }
    return buf.toString();
  }

  /// 无填充 RSA 加密 secretKey 反转后的 ASCII 字节，输出 256 位十六进制 encSecKey
  static String rsaEncSecKey(String secretKey) {
    final reversed = secretKey.split('').reversed.join();
    final bytes = ascii.encode(reversed);
    final hexBuf = StringBuffer();
    for (final b in bytes) {
      hexBuf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    final data = BigInt.parse(hexBuf.toString(), radix: 16);
    if (data >= _neteaseRsaModulus) {
      throw ArgumentError('secretKey out of RSA modulus range');
    }
    return data
        .modPow(_neteaseRsaExponent, _neteaseRsaModulus)
        .toRadixString(16)
        .padLeft(256, '0');
  }

  /// 双层 AES-128-CBC + RSA 封装网易云 weapi 请求体
  static Map<String, String> weapiEncrypt(
    Object payload, {
    String? secretKey,
  }) {
    final key = secretKey ?? randomSecretKey();
    final text = payload is String ? payload : jsonEncode(payload);
    final first = aes128CbcBase64(text, _neteasePresetKey, _neteaseIv);
    final params = aes128CbcBase64(first, key, _neteaseIv);
    return <String, String>{
      'params': params,
      'encSecKey': rsaEncSecKey(key),
    };
  }

  /// 生成 QQ 音乐 CGI 请求签名：zza + 12 位随机小写字母数字 + MD5(nonce + data)
  static String qqSign(String data, {String? randomPart}) {
    final suffix = randomPart ??
        List<String>.generate(
          12,
          (_) => _qqSignAlphabet[_rng.nextInt(_qqSignAlphabet.length)],
        ).join();
    final digest = md5.convert(utf8.encode('$_qqSignNonce$data')).toString();
    return '$_qqSignPrefix$suffix$digest'.toLowerCase();
  }

  static const Set<String> _cookieAttrNames = <String>{
    'path',
    'domain',
    'expires',
    'max-age',
    'samesite',
    'secure',
    'httponly',
    'priority',
    'partitioned',
  };

  /// 计算 UTF-8 文本的小写 MD5 十六进制摘要
  static String md5Hex(String text) => md5.convert(utf8.encode(text)).toString();

  /// 生成随机小写十六进制串（如网易云 NMTID 设备标识）
  static String randomHex([int length = 32]) {
    const hex = '0123456789abcdef';
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(hex[_rng.nextInt(16)]);
    }
    return buf.toString();
  }

  static Map<String, String> parseCookie(String? cookieHeader) {
    final result = <String, String>{};
    if (cookieHeader == null || cookieHeader.trim().isEmpty) return result;
    for (final part in cookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final key = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (key.isEmpty || _cookieAttrNames.contains(key.toLowerCase())) continue;
      result[key] = value;
    }
    return result;
  }

  /// 从 Set-Cookie 响应头（支持 package:http 逗号拼接格式及网易云 JSON `;;` 拼接格式）提取纯净 Cookie 串
  static String collectSetCookies(List<String> setCookieHeaders) {
    final jar = <String, String>{};
    final exp1970 = RegExp(r'expires=Thu,\s*01\s+Jan\s+1970', caseSensitive: false);
    for (final rawHeader in setCookieHeaders) {
      if (rawHeader.trim().isEmpty) continue;
      // 先按网易云 JSON cookie 的 `;;` 拆分，再安全拆分逗号拼接的多条 Set-Cookie（跳过 Expires 日期逗号）
      for (final block in rawHeader.split(';;')) {
        if (block.trim().isEmpty) continue;
        final entries = block.split(
          RegExp(r',(?=\s*[A-Za-z0-9_!#$%&*+\-.^`|~]+=)'),
        );
        for (final raw in entries) {
          final first = raw.split(';').first;
          final idx = first.indexOf('=');
          if (idx <= 0) continue;
          final key = first.substring(0, idx).trim();
          final value = first.substring(idx + 1).trim();
          if (key.isEmpty || _cookieAttrNames.contains(key.toLowerCase())) {
            continue;
          }
          if (value.isEmpty || exp1970.hasMatch(raw)) {
            jar.remove(key);
          } else {
            jar[key] = value;
          }
        }
      }
    }
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  static String mergeCookies(List<String> parts) {
    final jar = <String, String>{};
    for (final part in parts) {
      jar.addAll(parseCookie(part));
    }
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  static String neteaseCsrf(String cookieHeader) =>
      parseCookie(cookieHeader)['__csrf'] ?? '';

  static String qqUin(String cookieHeader) {
    final raw = parseCookie(cookieHeader)['uin'] ?? '';
    return raw
        .replaceFirst(RegExp(r'^o0?', caseSensitive: false), '')
        .replaceAll(RegExp(r'\D'), '');
  }
}
