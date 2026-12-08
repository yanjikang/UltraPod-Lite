import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ultrapod_lite/sources/local/audio_metadata_parser.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/local/local_music_scanner.dart';

void main() {
  test('AudioMetadataParser parses ID3v2.3 UTF-16 text frames and APIC artwork', () {
    final coverBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5, 6]);
    final id3Bytes = _buildId3v23Tag(
      title: '夜行磁带',
      artist: 'City Tape',
      album: 'Analog Night',
      track: '04/12',
      apicImage: coverBytes,
    );

    final parsed = AudioMetadataParser.parseBytes(
      id3Bytes,
      fileName: 'fallback.mp3',
    );

    expect(parsed.format, 'MP3');
    expect(parsed.title, '夜行磁带');
    expect(parsed.artist, 'City Tape');
    expect(parsed.album, 'Analog Night');
    expect(parsed.trackNumber, 4);
    expect(parsed.artworkBytes, equals(coverBytes));
  });

  test('AudioMetadataParser parses FLAC STREAMINFO, VORBIS_COMMENT and PICTURE', () {
    final coverBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 9, 8, 7, 6, 5]);
    final flacBytes = _buildFlacSample(
      sampleRate: 44100,
      totalSamples: 44100 * 185, // 185 秒
      comments: const [
        'TITLE=Warm Tube Master',
        'ARTIST=Studio One',
        'ALBUM=HiRes Sessions',
        'TRACKNUMBER=7',
      ],
      pictureBytes: coverBytes,
    );

    final parsed = AudioMetadataParser.parseBytes(
      flacBytes,
      fileName: 'track.flac',
    );

    expect(parsed.format, 'FLAC');
    expect(parsed.title, 'Warm Tube Master');
    expect(parsed.artist, 'Studio One');
    expect(parsed.album, 'HiRes Sessions');
    expect(parsed.trackNumber, 7);
    expect(parsed.duration.inSeconds, 185);
    expect(parsed.artworkBytes, equals(coverBytes));
  });

  test('AudioMetadataParser parses WAV duration & INFO tags', () {
    final wavBytes = _buildWavSample(durationSec: 12, title: 'Memo Riff', artist: 'Tape Lab');
    final parsed = AudioMetadataParser.parseBytes(wavBytes, fileName: 'sample.wav');

    expect(parsed.format, 'WAV');
    expect(parsed.title, 'Memo Riff');
    expect(parsed.artist, 'Tape Lab');
    expect(parsed.duration.inSeconds, 12);
  });

  test('LocalMusicScanner scans directory, links .lrc & persists into SQLite', () async {
    final tempDir = await Directory.systemTemp.createTemp('ultrapod_scan_test_');
    final store = LocalLibraryStore(overrideDbPath: ':memory:');
    await store.init();

    try {
      final subDir = Directory(p.join(tempDir.path, 'Synth_Collection'));
      await subDir.create(recursive: true);

      final flacData = _buildFlacSample(
        sampleRate: 48000,
        totalSamples: 48000 * 96,
        comments: const [
          'TITLE=Neon Horizon',
          'ARTIST=Retro Pulse',
          'ALBUM=1984 Tape',
          'TRACKNUMBER=2',
        ],
        pictureBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 10, 20, 30, 40]),
      );
      final audioFile = File(p.join(subDir.path, '02_neon.flac'));
      await audioFile.writeAsBytes(flacData);

      final lrcFile = File(p.join(subDir.path, '02_neon.lrc'));
      await lrcFile.writeAsString('[00:01.00]Neon lights over the wheel');

      final scanner = LocalMusicScanner(store: store);
      final scanned = await scanner.scanDirectoryAndCache(tempDir.path);
      expect(scanned.length, 1);

      final cached = await store.loadAllTracks();
      expect(cached.length, 1);
      expect(cached.first.title, 'Neon Horizon');
      expect(cached.first.artist, 'Retro Pulse');
      expect(cached.first.album, '1984 Tape');
      expect(cached.first.trackNumber, 2);
      expect(cached.first.duration.inSeconds, 96);
      expect(cached.first.lyrics, contains('Neon lights over the wheel'));
      expect(cached.first.artworkBytes, isNotNull);

      await store.updateTrackFavorite(cached.first.id, true);
      final updated = await store.loadAllTracks();
      expect(updated.first.isFavorite, isTrue);
    } finally {
      await store.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}

Uint8List _buildId3v23Tag({
  required String title,
  required String artist,
  required String album,
  required String track,
  required Uint8List apicImage,
}) {
  final frames = BytesBuilder();

  void addUtf16Frame(String id, String value) {
    final payload = BytesBuilder()..addByte(1); // UTF-16 with BOM
    payload.add([0xFF, 0xFE]); // LE BOM
    for (final unit in value.codeUnits) {
      payload.addByte(unit & 0xFF);
      payload.addByte((unit >> 8) & 0xFF);
    }
    final pBytes = payload.toBytes();
    frames.add(ascii.encode(id));
    frames.add(_u32BE(pBytes.length));
    frames.add([0, 0]);
    frames.add(pBytes);
  }

  addUtf16Frame('TIT2', title);
  addUtf16Frame('TPE1', artist);
  addUtf16Frame('TALB', album);
  addUtf16Frame('TRCK', track);

  // APIC frame
  final apicPayload = BytesBuilder()
    ..addByte(0) // Latin-1 encoding
    ..add(ascii.encode('image/png'))
    ..addByte(0) // MIME NUL
    ..addByte(3) // Front cover
    ..addByte(0) // Empty description NUL
    ..add(apicImage);
  final apicBytes = apicPayload.toBytes();
  frames
    ..add(ascii.encode('APIC'))
    ..add(_u32BE(apicBytes.length))
    ..add([0, 0])
    ..add(apicBytes);

  final body = frames.toBytes();
  final len = body.length;
  final synchsafe = [
    (len >> 21) & 0x7F,
    (len >> 14) & 0x7F,
    (len >> 7) & 0x7F,
    len & 0x7F,
  ];

  final out = BytesBuilder()
    ..add(ascii.encode('ID3'))
    ..add([3, 0, 0])
    ..add(synchsafe)
    ..add(body);
  return out.toBytes();
}

Uint8List _buildFlacSample({
  required int sampleRate,
  required int totalSamples,
  required List<String> comments,
  required Uint8List pictureBytes,
}) {
  final out = BytesBuilder()..add(ascii.encode('fLaC'));

  // Block 0: STREAMINFO (34 bytes)
  final streamInfo = Uint8List(34);
  streamInfo[10] = (sampleRate >> 12) & 0xFF;
  streamInfo[11] = (sampleRate >> 4) & 0xFF;
  streamInfo[12] = (sampleRate & 0x0F) << 4;
  streamInfo[13] = ((totalSamples >> 32) & 0x0F);
  final low = totalSamples & 0xFFFFFFFF;
  streamInfo[14] = (low >> 24) & 0xFF;
  streamInfo[15] = (low >> 16) & 0xFF;
  streamInfo[16] = (low >> 8) & 0xFF;
  streamInfo[17] = low & 0xFF;
  out
    ..add([0x00, 0x00, 0x00, 34])
    ..add(streamInfo);

  // Block 4: VORBIS_COMMENT
  final vc = BytesBuilder();
  final vendor = utf8.encode('UltraPodTest');
  vc
    ..add(_u32LE(vendor.length))
    ..add(vendor)
    ..add(_u32LE(comments.length));
  for (final c in comments) {
    final cb = utf8.encode(c);
    vc
      ..add(_u32LE(cb.length))
      ..add(cb);
  }
  final vcBytes = vc.toBytes();
  out
    ..add([
      0x04,
      (vcBytes.length >> 16) & 0xFF,
      (vcBytes.length >> 8) & 0xFF,
      vcBytes.length & 0xFF,
    ])
    ..add(vcBytes);

  // Block 6 (Last): PICTURE
  final mime = ascii.encode('image/jpeg');
  final pic = BytesBuilder()
    ..add(_u32BE(3)) // Front cover
    ..add(_u32BE(mime.length))
    ..add(mime)
    ..add(_u32BE(0)) // empty desc
    ..add(Uint8List(16)) // w, h, depth, colors
    ..add(_u32BE(pictureBytes.length))
    ..add(pictureBytes);
  final picBytes = pic.toBytes();
  out
    ..add([
      0x80 | 0x06, // isLast = 1, type = 6
      (picBytes.length >> 16) & 0xFF,
      (picBytes.length >> 8) & 0xFF,
      picBytes.length & 0xFF,
    ])
    ..add(picBytes);

  return out.toBytes();
}

Uint8List _buildWavSample({
  required int durationSec,
  required String title,
  required String artist,
}) {
  const byteRate = 8000;
  final dataLen = byteRate * durationSec;

  final info = BytesBuilder()..add(ascii.encode('INFO'));
  void addInfo(String id, String text) {
    final b = utf8.encode('$text\u0000');
    info
      ..add(ascii.encode(id))
      ..add(_u32LE(b.length))
      ..add(b);
    if (b.length.isOdd) info.addByte(0);
  }

  addInfo('INAM', title);
  addInfo('IART', artist);
  final infoBytes = info.toBytes();

  final fmt = BytesBuilder()
    ..add([1, 0]) // PCM
    ..add([1, 0]) // Mono
    ..add(_u32LE(8000)) // sampleRate
    ..add(_u32LE(byteRate)) // byteRate
    ..add([1, 0, 8, 0]); // blockAlign, bitsPerSample
  final fmtBytes = fmt.toBytes();

  final body = BytesBuilder()
    ..add(ascii.encode('WAVE'))
    ..add(ascii.encode('fmt '))
    ..add(_u32LE(fmtBytes.length))
    ..add(fmtBytes)
    ..add(ascii.encode('LIST'))
    ..add(_u32LE(infoBytes.length))
    ..add(infoBytes)
    ..add(ascii.encode('data'))
    ..add(_u32LE(dataLen))
    ..add(Uint8List(64)); // 仅需头部即可解析 chunkSize

  final bodyBytes = body.toBytes();
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(_u32LE(bodyBytes.length))
        ..add(bodyBytes))
      .toBytes();
}

List<int> _u32BE(int v) => [
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ];

List<int> _u32LE(int v) => [
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ];
