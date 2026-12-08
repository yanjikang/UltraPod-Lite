import 'dart:math' as math;
import 'dart:typed_data';

/// 生成轻量的复古电钢温暖和弦 WAV PCM 字节流（8kHz 16-bit Mono），
/// 使未关联外部磁盘文件的预置曲目在 just_audio 真机/桌面引擎中也可真实解码、Seek 与倍速试听。
class DemoToneWavGenerator {
  static final Map<int, Uint8List> _cache = {};

  static Uint8List generateChordWav({
    int seed = 0,
    int durationSeconds = 12,
  }) {
    return _cache.putIfAbsent(seed, () {
      const sampleRate = 8000;
      const numChannels = 1;
      const bitsPerSample = 16;
      const bytesPerSample = bitsPerSample ~/ 8;
      const byteRate = sampleRate * numChannels * bytesPerSample;
      const blockAlign = numChannels * bytesPerSample;

      final totalSamples = sampleRate * durationSeconds;
      final dataSize = totalSamples * blockAlign;
      final buffer = ByteData(44 + dataSize);

      // RIFF header
      _writeAscii(buffer, 0, 'RIFF');
      buffer.setUint32(4, 36 + dataSize, Endian.little);
      _writeAscii(buffer, 8, 'WAVE');
      _writeAscii(buffer, 12, 'fmt ');
      buffer.setUint32(16, 16, Endian.little); // PCM fmt chunk size
      buffer.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
      buffer.setUint16(22, numChannels, Endian.little);
      buffer.setUint32(24, sampleRate, Endian.little);
      buffer.setUint32(28, byteRate, Endian.little);
      buffer.setUint16(32, blockAlign, Endian.little);
      buffer.setUint16(34, bitsPerSample, Endian.little);
      _writeAscii(buffer, 36, 'data');
      buffer.setUint32(40, dataSize, Endian.little);

      // 根据曲目种子挑选温暖复古大七/九和弦频率
      const chords = [
        [261.63, 329.63, 392.00, 493.88], // Cmaj7
        [220.00, 261.63, 329.63, 392.00], // Am7
        [174.61, 220.00, 261.63, 329.63], // Fmaj7
        [196.00, 246.94, 293.66, 392.00], // G6
      ];
      final freqs = chords[seed.abs() % chords.length];

      for (var i = 0; i < totalSamples; i++) {
        final t = i / sampleRate;
        // 每 2 秒轻柔呼吸包络
        final phraseT = t % 2.0;
        final attack = (phraseT / 0.12).clamp(0.0, 1.0);
        final decay = math.exp(-phraseT * 0.85);
        final env = attack * decay * 0.22;

        var sample = 0.0;
        for (var n = 0; n < freqs.length; n++) {
          sample += math.sin(2 * math.pi * freqs[n] * t) / freqs.length;
        }
        final pcm = (sample * env * 32767).round().clamp(-32768, 32767);
        buffer.setInt16(44 + i * 2, pcm, Endian.little);
      }

      return buffer.buffer.asUint8List();
    });
  }

  static void _writeAscii(ByteData bd, int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bd.setUint8(offset + i, s.codeUnitAt(i));
    }
  }
}
