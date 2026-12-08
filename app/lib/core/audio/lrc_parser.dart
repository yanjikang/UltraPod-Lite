class LrcLine {
  final Duration timestamp;
  final String text;

  const LrcLine({required this.timestamp, required this.text});
}

/// 标准 LRC 同步歌词解析与进度匹配器
class LrcDocument {
  final List<LrcLine> lines;
  final bool isSynced;

  const LrcDocument({required this.lines, required this.isSynced});

  static final RegExp _tagRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  factory LrcDocument.parse(String? rawLyrics) {
    if (rawLyrics == null || rawLyrics.trim().isEmpty) {
      return const LrcDocument(lines: [], isSynced: false);
    }

    final synced = <LrcLine>[];
    final plain = <String>[];

    for (final rawLine in rawLyrics.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final matches = _tagRegex.allMatches(line).toList();
      if (matches.isEmpty) {
        // 跳过 [ti:...] [ar:...] 等元信息标签
        if (RegExp(r'^\[[a-zA-Z]+:.*\]$').hasMatch(line)) continue;
        plain.add(line);
        continue;
      }

      final text = line.replaceAll(_tagRegex, '').trim();
      if (text.isEmpty) continue;

      for (final m in matches) {
        final min = int.tryParse(m.group(1)!) ?? 0;
        final sec = int.tryParse(m.group(2)!) ?? 0;
        final fracStr = m.group(3) ?? '0';
        final ms = fracStr.length == 1
            ? (int.tryParse(fracStr) ?? 0) * 100
            : (fracStr.length == 2
                ? (int.tryParse(fracStr) ?? 0) * 10
                : (int.tryParse(fracStr) ?? 0));
        synced.add(
          LrcLine(
            timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
            text: text,
          ),
        );
      }
    }

    if (synced.isNotEmpty) {
      synced.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return LrcDocument(lines: synced, isSynced: true);
    }

    return LrcDocument(
      lines: [
        for (var i = 0; i < plain.length; i++)
          LrcLine(timestamp: Duration(seconds: i * 5), text: plain[i]),
      ],
      isSynced: false,
    );
  }

  int activeIndexAt(Duration position) {
    if (lines.isEmpty) return -1;
    if (!isSynced) return 0;
    for (var i = lines.length - 1; i >= 0; i--) {
      if (position >= lines[i].timestamp) {
        return i;
      }
    }
    return 0;
  }
}
