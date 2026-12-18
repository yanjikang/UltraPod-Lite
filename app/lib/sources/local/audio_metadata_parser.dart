import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color;
import 'package:path/path.dart' as p;
import '../../core/models/audio_models.dart';

class ParsedAudioMetadata {
  final String title;
  final String artist;
  final String album;
  final int trackNumber;
  final Duration duration;
  final Uint8List? artworkBytes;
  final String? lyrics;
  final String format;

  const ParsedAudioMetadata({
    required this.title,
    required this.artist,
    required this.album,
    required this.trackNumber,
    required this.duration,
    this.artworkBytes,
    this.lyrics,
    required this.format,
  });
}

/// 纯 Dart 跨平台音频标签与内嵌封面二进制解析器
/// 支持 MP3 (ID3v2.3/2.4 + APIC + ID3v1)、FLAC (STREAMINFO + VorbisComment + PICTURE)、
/// M4A/MP4 (mvhd + ilst + covr) 及 WAV (RIFF fmt/data/INFO/id3)
class AudioMetadataParser {
  static const Set<String> supportedExtensions = {
    'mp3',
    'flac',
    'm4a',
    'aac',
    'wav',
    'ogg',
  };

  static bool isSupportedFileName(String fileName) {
    final ext = p.extension(fileName).toLowerCase().replaceFirst('.', '');
    return supportedExtensions.contains(ext);
  }

  /// 从文件二进制字节流与路径解析完整曲目模型
  static TrackModel parseToTrack({
    required String fileName,
    required Uint8List bytes,
    String? filePath,
    String? folderPath,
    int? totalFileSize,
    String? externalLyrics,
    Uint8List? externalArtwork,
    String? externalMotionArtworkPath,
  }) {
    final meta = parseBytes(
      bytes,
      fileName: fileName,
      folderName: folderPath != null ? p.basename(folderPath) : null,
      totalFileSize: totalFileSize ?? bytes.length,
    );

    final idSeed = filePath ?? '$folderPath/$fileName-${bytes.length}';
    final id = 'local-${_stableHashHex(idSeed)}';
    final albumKey = 'local-alb-${_stableHashHex("${meta.album}|${meta.artist}")}';
    final palette = _paletteForSeed(meta.album);

    return TrackModel(
      id: id,
      sourceType: AudioSourceType.local,
      title: meta.title,
      artist: meta.artist,
      album: meta.album,
      albumId: albumKey,
      trackNumber: meta.trackNumber,
      duration: meta.duration,
      uri: filePath,
      folderPath: folderPath ?? 'Music/Imported',
      artworkBytes: meta.artworkBytes ?? externalArtwork,
      motionArtworkPath: externalMotionArtworkPath,
      coverPrimary: palette.$1,
      coverSecondary: palette.$2,
      lyrics: (meta.lyrics != null && meta.lyrics!.trim().isNotEmpty)
          ? meta.lyrics
          : externalLyrics,
      format: meta.format,
    );
  }

  static ParsedAudioMetadata parseBytes(
    Uint8List bytes, {
    required String fileName,
    String? folderName,
    int? totalFileSize,
  }) {
    final ext = p.extension(fileName).toLowerCase().replaceFirst('.', '');
    final format = ext.isEmpty ? 'AUDIO' : ext.toUpperCase();
    final fallback = _fallbackFromFileName(fileName, folderName: folderName);

    final acc = _MetaAccumulator(format: format);

    try {
      if (_matchesAscii(bytes, 0, 'fLaC')) {
        acc.format = 'FLAC';
        _parseFlac(bytes, acc);
      } else if (_matchesAscii(bytes, 0, 'RIFF') &&
          bytes.length >= 12 &&
          _matchesAscii(bytes, 8, 'WAVE')) {
        acc.format = 'WAV';
        _parseWav(bytes, acc);
      } else if (bytes.length >= 8 && _matchesAscii(bytes, 4, 'ftyp')) {
        acc.format = ext == 'aac' ? 'AAC' : 'M4A';
        _parseMp4(bytes, acc);
      } else {
        if (_matchesAscii(bytes, 0, 'ID3')) {
          final tagEnd = _parseId3v2(bytes, 0, acc);
          if (acc.duration == null) {
            _estimateMp3Duration(
              bytes,
              tagEnd,
              totalFileSize ?? bytes.length,
              acc,
            );
          }
        } else if (ext == 'mp3') {
          _estimateMp3Duration(bytes, 0, totalFileSize ?? bytes.length, acc);
        }
        _parseId3v1(bytes, acc);
      }
    } catch (_) {
      // 畸形标签降级至文件名信息，绝不中断曲库扫描
    }

    return ParsedAudioMetadata(
      title: _nonEmpty(acc.title) ?? fallback.title,
      artist: _nonEmpty(acc.artist) ?? fallback.artist,
      album: _nonEmpty(acc.album) ?? fallback.album,
      trackNumber: acc.trackNumber ?? fallback.trackNumber,
      duration: (acc.duration != null && acc.duration!.inSeconds > 0)
          ? acc.duration!
          : const Duration(seconds: 210),
      artworkBytes: acc.artworkBytes,
      lyrics: acc.lyrics,
      format: acc.format,
    );
  }

  // -------------------- MP3 ID3v2 / ID3v1 --------------------

  static int _parseId3v2(Uint8List data, int baseOffset, _MetaAccumulator acc) {
    if (data.length < baseOffset + 10) return baseOffset;
    if (!_matchesAscii(data, baseOffset, 'ID3')) return baseOffset;

    final version = data[baseOffset + 3];
    final flags = data[baseOffset + 5];
    final tagSize = _readSynchsafe32(data, baseOffset + 6);
    final tagEnd = (baseOffset + 10 + tagSize).clamp(0, data.length);

    var pos = baseOffset + 10;
    // 跳过扩展头
    if ((flags & 0x40) != 0 && pos + 4 <= tagEnd) {
      final extSize = version == 4
          ? _readSynchsafe32(data, pos)
          : _readUint32BE(data, pos);
      pos += (version == 3 ? 4 + extSize : extSize);
    }

    final headerSize = version == 2 ? 6 : 10;
    while (pos + headerSize <= tagEnd) {
      if (data[pos] == 0) break; // Padding 区域

      String frameId;
      int frameSize;
      int frameFlags = 0;

      if (version == 2) {
        frameId = ascii.decode(data.sublist(pos, pos + 3), allowInvalid: true);
        frameSize = (data[pos + 3] << 16) | (data[pos + 4] << 8) | data[pos + 5];
      } else {
        frameId = ascii.decode(data.sublist(pos, pos + 4), allowInvalid: true);
        frameSize = version == 4
            ? _readSynchsafe32(data, pos + 4)
            : _readUint32BE(data, pos + 4);
        frameFlags = (data[pos + 8] << 8) | data[pos + 9];
      }

      pos += headerSize;
      if (frameSize <= 0 || pos + frameSize > tagEnd) break;

      var payload = Uint8List.sublistView(data, pos, pos + frameSize);
      pos += frameSize;

      // ID3v2.4 Frame Unsynchronisation 还原
      if (version == 4 && (frameFlags & 0x0002) != 0) {
        payload = _removeUnsync(payload);
      }

      switch (frameId) {
        case 'TIT2':
        case 'TT2':
          acc.title ??= _decodeId3TextFrame(payload);
          break;
        case 'TPE1':
        case 'TP1':
          acc.artist = _decodeId3TextFrame(payload) ?? acc.artist;
          break;
        case 'TPE2':
        case 'TP2':
          acc.artist ??= _decodeId3TextFrame(payload);
          break;
        case 'TALB':
        case 'TAL':
          acc.album ??= _decodeId3TextFrame(payload);
          break;
        case 'TRCK':
        case 'TRK':
          acc.trackNumber ??= _parseTrackNum(_decodeId3TextFrame(payload));
          break;
        case 'TLEN':
          final ms = int.tryParse(_decodeId3TextFrame(payload) ?? '');
          if (ms != null && ms > 0) {
            acc.duration = Duration(milliseconds: ms);
          }
          break;
        case 'USLT':
          acc.lyrics ??= _decodeId3Uslt(payload);
          break;
        case 'APIC':
          acc.artworkBytes ??= _decodeId3Apic(payload);
          break;
      }
    }
    return tagEnd;
  }

  static void _parseId3v1(Uint8List data, _MetaAccumulator acc) {
    if (data.length < 128) return;
    final start = data.length - 128;
    if (!_matchesAscii(data, start, 'TAG')) return;
    acc.title ??= _decodeTrimmedBytes(data.sublist(start + 3, start + 33));
    acc.artist ??= _decodeTrimmedBytes(data.sublist(start + 33, start + 63));
    acc.album ??= _decodeTrimmedBytes(data.sublist(start + 63, start + 93));
    if (acc.trackNumber == null && data[start + 125] == 0 && data[start + 126] > 0) {
      acc.trackNumber = data[start + 126];
    }
  }

  static void _estimateMp3Duration(
    Uint8List data,
    int searchOffset,
    int totalFileSize,
    _MetaAccumulator acc,
  ) {
    const bitratesV1L3 = [
      0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
    ];
    final limit = (searchOffset + 4096).clamp(0, data.length - 4);
    for (var i = searchOffset; i < limit; i++) {
      if (data[i] == 0xFF && (data[i + 1] & 0xE0) == 0xE0) {
        final bitrateIdx = (data[i + 2] >> 4) & 0x0F;
        final kbps = bitratesV1L3[bitrateIdx];
        if (kbps > 0) {
          final audioBytes = totalFileSize - searchOffset;
          if (audioBytes > 0) {
            final sec = ((audioBytes * 8) / (kbps * 1000)).round();
            if (sec > 0) acc.duration = Duration(seconds: sec);
          }
          return;
        }
      }
    }
  }

  static String? _decodeId3TextFrame(Uint8List payload) {
    if (payload.isEmpty) return null;
    final encoding = payload[0];
    final body = Uint8List.sublistView(payload, 1);
    return _decodeId3EncodedString(body, encoding);
  }

  static String? _decodeId3Uslt(Uint8List payload) {
    if (payload.length < 5) return null;
    final encoding = payload[0];
    // 跳过 1B encoding + 3B language
    final afterLang = Uint8List.sublistView(payload, 4);
    final termIdx = _findStringTerminator(afterLang, encoding);
    final step = (encoding == 1 || encoding == 2) ? 2 : 1;
    final textStart = termIdx >= 0 ? (termIdx + step) : 0;
    if (textStart >= afterLang.length) return null;
    return _decodeId3EncodedString(
      Uint8List.sublistView(afterLang, textStart),
      encoding,
    );
  }

  static Uint8List? _decodeId3Apic(Uint8List payload) {
    if (payload.length < 12) return null;
    final encoding = payload[0];
    var cursor = 1;
    // MIME (Latin-1 null-terminated)
    while (cursor < payload.length && payload[cursor] != 0) {
      cursor++;
    }
    cursor++; // skip NUL
    if (cursor >= payload.length) return null;
    cursor++; // skip picture type (1B)
    if (cursor >= payload.length) return null;

    final rest = Uint8List.sublistView(payload, cursor);
    final descTerm = _findStringTerminator(rest, encoding);
    final step = (encoding == 1 || encoding == 2) ? 2 : 1;
    final imgStart = descTerm >= 0 ? (cursor + descTerm + step) : cursor;
    if (imgStart >= payload.length) return null;

    final imgBytes = Uint8List.fromList(payload.sublist(imgStart));
    return imgBytes.length >= 8 ? imgBytes : null;
  }

  static int _findStringTerminator(Uint8List buf, int encoding) {
    if (encoding == 1 || encoding == 2) {
      for (var i = 0; i + 1 < buf.length; i += 2) {
        if (buf[i] == 0 && buf[i + 1] == 0) return i;
      }
      return -1;
    }
    for (var i = 0; i < buf.length; i++) {
      if (buf[i] == 0) return i;
    }
    return -1;
  }

  static String? _decodeId3EncodedString(Uint8List bytes, int encoding) {
    if (bytes.isEmpty) return null;
    String decoded;
    if (encoding == 3) {
      decoded = utf8.decode(bytes, allowMalformed: true);
    } else if (encoding == 1 || encoding == 2) {
      decoded = _decodeUtf16(bytes, bigEndianDefault: encoding == 2);
    } else {
      decoded = _decodeTrimmedBytes(bytes) ?? '';
    }
    final cleaned = decoded.replaceAll('\u0000', '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String _decodeUtf16(Uint8List bytes, {required bool bigEndianDefault}) {
    if (bytes.length < 2) return '';
    var offset = 0;
    var bigEndian = bigEndianDefault;
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      bigEndian = false;
      offset = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      bigEndian = true;
      offset = 2;
    }
    final units = <int>[];
    for (var i = offset; i + 1 < bytes.length; i += 2) {
      final code = bigEndian
          ? ((bytes[i] << 8) | bytes[i + 1])
          : (bytes[i] | (bytes[i + 1] << 8));
      if (code == 0) break;
      units.add(code);
    }
    return String.fromCharCodes(units);
  }

  static Uint8List _removeUnsync(Uint8List src) {
    final out = <int>[];
    for (var i = 0; i < src.length; i++) {
      out.add(src[i]);
      if (src[i] == 0xFF && i + 1 < src.length && src[i + 1] == 0x00) {
        i++;
      }
    }
    return Uint8List.fromList(out);
  }

  // -------------------- FLAC --------------------

  static void _parseFlac(Uint8List data, _MetaAccumulator acc) {
    var pos = 4;
    var isLast = false;
    while (!isLast && pos + 4 <= data.length) {
      final header = data[pos];
      isLast = (header & 0x80) != 0;
      final blockType = header & 0x7F;
      final blockLen =
          (data[pos + 1] << 16) | (data[pos + 2] << 8) | data[pos + 3];
      pos += 4;
      if (blockLen < 0 || pos + blockLen > data.length) break;

      final block = Uint8List.sublistView(data, pos, pos + blockLen);
      pos += blockLen;

      if (blockType == 0 && block.length >= 18) {
        // STREAMINFO
        final sampleRate =
            (block[10] << 12) | (block[11] << 4) | ((block[12] >> 4) & 0x0F);
        final highSamples = block[13] & 0x0F;
        final lowSamples = _readUint32BE(block, 14);
        final totalSamples = (highSamples * 0x100000000) + lowSamples;
        if (sampleRate > 0 && totalSamples > 0) {
          acc.duration = Duration(
            milliseconds: ((totalSamples * 1000) / sampleRate).round(),
          );
        }
      } else if (blockType == 4) {
        // VORBIS_COMMENT (Little-Endian)
        _parseVorbisComment(block, acc);
      } else if (blockType == 6) {
        // PICTURE (Big-Endian)
        acc.artworkBytes ??= _parseFlacPicture(block);
      }
    }
  }

  static void _parseVorbisComment(Uint8List block, _MetaAccumulator acc) {
    if (block.length < 8) return;
    var cursor = 0;
    final vendorLen = _readUint32LE(block, cursor);
    cursor += 4 + vendorLen;
    if (cursor + 4 > block.length) return;

    final count = _readUint32LE(block, cursor);
    cursor += 4;

    for (var i = 0; i < count && cursor + 4 <= block.length; i++) {
      final len = _readUint32LE(block, cursor);
      cursor += 4;
      if (len < 0 || cursor + len > block.length) break;
      final raw = utf8.decode(
        Uint8List.sublistView(block, cursor, cursor + len),
        allowMalformed: true,
      );
      cursor += len;
      final eq = raw.indexOf('=');
      if (eq <= 0) continue;
      final key = raw.substring(0, eq).trim().toUpperCase();
      final val = raw.substring(eq + 1).trim();
      if (val.isEmpty) continue;

      switch (key) {
        case 'TITLE':
          acc.title ??= val;
          break;
        case 'ARTIST':
          acc.artist = val;
          break;
        case 'ALBUMARTIST':
          acc.artist ??= val;
          break;
        case 'ALBUM':
          acc.album ??= val;
          break;
        case 'TRACKNUMBER':
          acc.trackNumber ??= _parseTrackNum(val);
          break;
        case 'LYRICS':
        case 'UNSYNCEDLYRICS':
          acc.lyrics ??= val;
          break;
      }
    }
  }

  static Uint8List? _parseFlacPicture(Uint8List block) {
    if (block.length < 32) return null;
    var cursor = 4; // skip picture type
    final mimeLen = _readUint32BE(block, cursor);
    cursor += 4 + mimeLen;
    if (cursor + 4 > block.length) return null;
    final descLen = _readUint32BE(block, cursor);
    cursor += 4 + descLen + 16; // skip width, height, depth, colors
    if (cursor + 4 > block.length) return null;
    final imgLen = _readUint32BE(block, cursor);
    cursor += 4;
    if (imgLen <= 0 || cursor + imgLen > block.length) return null;
    return Uint8List.fromList(block.sublist(cursor, cursor + imgLen));
  }

  // -------------------- M4A / MP4 --------------------

  static void _parseMp4(Uint8List data, _MetaAccumulator acc) {
    _walkMp4Boxes(data, 0, data.length, acc);
  }

  static void _walkMp4Boxes(
    Uint8List data,
    int start,
    int end,
    _MetaAccumulator acc,
  ) {
    var pos = start;
    while (pos + 8 <= end) {
      var boxSize = _readUint32BE(data, pos);
      final typeBytes = data.sublist(pos + 4, pos + 8);
      final type = latin1.decode(typeBytes);
      var headerLen = 8;

      if (boxSize == 1) {
        if (pos + 16 > end) break;
        boxSize = (_readUint32BE(data, pos + 8) * 0x100000000) +
            _readUint32BE(data, pos + 12);
        headerLen = 16;
      } else if (boxSize == 0) {
        boxSize = end - pos;
      }

      if (boxSize < headerLen || pos + boxSize > end) break;
      final contentStart = pos + headerLen;
      final boxEnd = pos + boxSize;

      if (type == 'moov' || type == 'udta' || type == 'ilst') {
        _walkMp4Boxes(data, contentStart, boxEnd, acc);
      } else if (type == 'meta') {
        // meta 为 FullBox (4B version + flags)
        if (contentStart + 4 < boxEnd) {
          _walkMp4Boxes(data, contentStart + 4, boxEnd, acc);
        }
      } else if (type == 'mvhd') {
        _parseMp4Mvhd(data, contentStart, boxEnd, acc);
      } else if (type == '\u00A9nam') {
        acc.title ??= _extractMp4DataText(data, contentStart, boxEnd);
      } else if (type == '\u00A9ART' || type == 'aART') {
        acc.artist ??= _extractMp4DataText(data, contentStart, boxEnd);
      } else if (type == '\u00A9alb') {
        acc.album ??= _extractMp4DataText(data, contentStart, boxEnd);
      } else if (type == '\u00A9lyr') {
        acc.lyrics ??= _extractMp4DataText(data, contentStart, boxEnd);
      } else if (type == 'trkn') {
        final raw = _extractMp4DataBytes(data, contentStart, boxEnd);
        if (raw != null && raw.length >= 4) {
          final trk = (raw[2] << 8) | raw[3];
          if (trk > 0) acc.trackNumber ??= trk;
        }
      } else if (type == 'covr') {
        acc.artworkBytes ??= _extractMp4DataBytes(data, contentStart, boxEnd);
      }

      pos = boxEnd;
    }
  }

  static void _parseMp4Mvhd(
    Uint8List data,
    int start,
    int end,
    _MetaAccumulator acc,
  ) {
    if (start + 20 > end) return;
    final version = data[start];
    if (version == 0 && start + 20 <= end) {
      final scale = _readUint32BE(data, start + 12);
      final dur = _readUint32BE(data, start + 16);
      if (scale > 0 && dur > 0) {
        acc.duration = Duration(milliseconds: ((dur * 1000) / scale).round());
      }
    } else if (version == 1 && start + 32 <= end) {
      final scale = _readUint32BE(data, start + 20);
      final dur = (_readUint32BE(data, start + 24) * 0x100000000) +
          _readUint32BE(data, start + 28);
      if (scale > 0 && dur > 0) {
        acc.duration = Duration(milliseconds: ((dur * 1000) / scale).round());
      }
    }
  }

  static Uint8List? _extractMp4DataBytes(Uint8List data, int start, int end) {
    var pos = start;
    while (pos + 16 <= end) {
      final subSize = _readUint32BE(data, pos);
      if (subSize < 16 || pos + subSize > end) break;
      if (_matchesAscii(data, pos + 4, 'data')) {
        return Uint8List.fromList(data.sublist(pos + 16, pos + subSize));
      }
      pos += subSize;
    }
    return null;
  }

  static String? _extractMp4DataText(Uint8List data, int start, int end) {
    final bytes = _extractMp4DataBytes(data, start, end);
    if (bytes == null || bytes.isEmpty) return null;
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    return text.isEmpty ? null : text;
  }

  // -------------------- WAV (RIFF) --------------------

  static void _parseWav(Uint8List data, _MetaAccumulator acc) {
    var pos = 12;
    var byteRate = 0;
    var dataChunkBytes = 0;

    while (pos + 8 <= data.length) {
      final chunkId = ascii.decode(data.sublist(pos, pos + 4), allowInvalid: true);
      final chunkSize = _readUint32LE(data, pos + 4);
      final contentStart = pos + 8;
      final chunkEnd = (contentStart + chunkSize).clamp(0, data.length);

      if (chunkId == 'fmt ' && chunkSize >= 12 && contentStart + 12 <= data.length) {
        byteRate = _readUint32LE(data, contentStart + 8);
      } else if (chunkId == 'data') {
        dataChunkBytes = chunkSize;
      } else if (chunkId == 'LIST' &&
          contentStart + 4 <= chunkEnd &&
          _matchesAscii(data, contentStart, 'INFO')) {
        _parseWavInfoList(data, contentStart + 4, chunkEnd, acc);
      } else if (chunkId.toLowerCase() == 'id3 ') {
        _parseId3v2(data, contentStart, acc);
      }

      pos = contentStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }

    if (byteRate > 0 && dataChunkBytes > 0) {
      acc.duration = Duration(
        milliseconds: ((dataChunkBytes * 1000) / byteRate).round(),
      );
    }
  }

  static void _parseWavInfoList(
    Uint8List data,
    int start,
    int end,
    _MetaAccumulator acc,
  ) {
    var pos = start;
    while (pos + 8 <= end) {
      final id = ascii.decode(data.sublist(pos, pos + 4), allowInvalid: true);
      final sz = _readUint32LE(data, pos + 4);
      final valStart = pos + 8;
      final valEnd = (valStart + sz).clamp(0, end);
      if (valEnd > valStart) {
        final str = _decodeTrimmedBytes(data.sublist(valStart, valEnd));
        switch (id) {
          case 'INAM':
            acc.title ??= str;
            break;
          case 'IART':
            acc.artist ??= str;
            break;
          case 'IPRD':
            acc.album ??= str;
            break;
          case 'ITRK':
            acc.trackNumber ??= _parseTrackNum(str);
            break;
        }
      }
      pos = valStart + sz + (sz.isOdd ? 1 : 0);
    }
  }

  // -------------------- Helpers --------------------

  static ({String title, String artist, String album, int trackNumber})
      _fallbackFromFileName(String fileName, {String? folderName}) {
    final stem = p.basenameWithoutExtension(fileName).trim();
    var working = stem;
    var trackNum = 1;

    final leadMatch = RegExp(r'^(\d{1,3})[\s._-]+(.+)$').firstMatch(working);
    if (leadMatch != null) {
      trackNum = int.tryParse(leadMatch.group(1)!) ?? 1;
      working = leadMatch.group(2)!.trim();
    }

    var artist = '未知艺术家';
    var title = working.isEmpty ? '未命名曲目' : working;
    final dashIdx = working.indexOf(' - ');
    if (dashIdx > 0 && dashIdx + 3 < working.length) {
      artist = working.substring(0, dashIdx).trim();
      title = working.substring(dashIdx + 3).trim();
    }

    final album = (folderName != null &&
            folderName.trim().isNotEmpty &&
            folderName != '.' &&
            folderName != '/')
        ? folderName.trim()
        : '本地导入专辑';

    return (
      title: title,
      artist: artist,
      album: album,
      trackNumber: trackNum,
    );
  }

  static String? _decodeTrimmedBytes(List<int> raw) {
    var end = raw.length;
    while (end > 0 && raw[end - 1] == 0) {
      end--;
    }
    if (end <= 0) return null;
    final slice = raw.sublist(0, end);
    try {
      final s = utf8.decode(slice).trim();
      return s.isEmpty ? null : s;
    } catch (_) {
      final s = latin1.decode(slice).trim();
      return s.isEmpty ? null : s;
    }
  }

  static int? _parseTrackNum(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final firstPart = raw.split('/').first.trim();
    final n = int.tryParse(firstPart);
    return (n != null && n > 0) ? n : null;
  }

  static String? _nonEmpty(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v.trim();

  static bool _matchesAscii(Uint8List data, int offset, String asciiStr) {
    if (offset < 0 || offset + asciiStr.length > data.length) return false;
    for (var i = 0; i < asciiStr.length; i++) {
      if (data[offset + i] != asciiStr.codeUnitAt(i)) return false;
    }
    return true;
  }

  static int _readSynchsafe32(Uint8List d, int o) {
    return ((d[o] & 0x7F) << 21) |
        ((d[o + 1] & 0x7F) << 14) |
        ((d[o + 2] & 0x7F) << 7) |
        (d[o + 3] & 0x7F);
  }

  static int _readUint32BE(Uint8List d, int o) {
    return ((d[o] << 24) & 0xFFFFFFFF) |
        (d[o + 1] << 16) |
        (d[o + 2] << 8) |
        d[o + 3];
  }

  static int _readUint32LE(Uint8List d, int o) {
    return d[o] |
        (d[o + 1] << 8) |
        (d[o + 2] << 16) |
        ((d[o + 3] << 24) & 0xFFFFFFFF);
  }

  static String _stableHashHex(String input) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static (Color, Color) _paletteForSeed(String seed) {
    const palettes = [
      (Color(0xFF1E3A8A), Color(0xFF38BDF8)),
      (Color(0xFF065F46), Color(0xFF34D399)),
      (Color(0xFF9A3412), Color(0xFFFB923C)),
      (Color(0xFF4C1D95), Color(0xFFC084FC)),
      (Color(0xFF881337), Color(0xFFFB7185)),
      (Color(0xFF374151), Color(0xFFD1D5DB)),
    ];
    final idx = seed.codeUnits.fold<int>(0, (a, b) => a + b) % palettes.length;
    return palettes[idx];
  }
}

class _MetaAccumulator {
  String? title;
  String? artist;
  String? album;
  int? trackNumber;
  Duration? duration;
  Uint8List? artworkBytes;
  String? lyrics;
  String format;

  _MetaAccumulator({required this.format});
}
