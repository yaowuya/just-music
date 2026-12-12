import 'dart:convert';

/// 一条同步歌词，时间戳为距曲目起点的毫秒数。
typedef LyricLine = ({int timeMs, String text});

final _stamp = RegExp(r'\[(\d{1,3}):([0-5]?\d)(?:[.:](\d{1,3}))?\]');

/// 将 LRC 中每个时间戳展开为一条歌词，跳过无时间戳或无正文的行，按时间升序返回。
List<LyricLine> parseLyrics(String raw) {
  final lines = <LyricLine>[];
  for (final row in const LineSplitter().convert(raw)) {
    final text = row.replaceAll(_stamp, '').trim();
    if (text.isEmpty) continue;
    for (final stamp in _stamp.allMatches(row)) {
      final seconds = int.parse(stamp[1]!) * 60 + int.parse(stamp[2]!);
      final fraction = int.parse((stamp[3] ?? '').padRight(3, '0'));
      lines.add((timeMs: seconds * 1000 + fraction, text: text));
    }
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

/// [lines] 须按时间升序排列，时间戳相同时取最后一条。
/// Index of the latest line reached, or -1 before the first timestamp.
int lyricIndexAt(List<LyricLine> lines, int positionMs) {
  var low = 0;
  var high = lines.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (lines[mid].timeMs <= positionMs) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low - 1;
}
