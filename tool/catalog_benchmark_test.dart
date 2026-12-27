import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/model.dart';

void main() {
  test('10k synthetic catalog, host flutter_tester, times in us', () {
    final c = Library();
    final rng = Random(127);
    for (int s = 0; s < 8; s++) {
      c.sources['$s'] = Source('$s', 'Studio $s');
    }
    for (int i = 0; i < 10000; i++) {
      final t = Track.fromMap({
        'uri': 'content://music/$i',
        'sourceId': '${i % 8}',
        'title': 'Track ${rng.nextInt(20000)} - 曲目 $i',
        'artist': 'Singer ${i % 317}',
        'album': 'Album ${i % 120}',
        'folder': 'Music/Mixes/${i % 40}',
        'added': i,
      });
      c.tracks[t.id] = t;
    }
    c.reconcile();
    c.setSort('歌曲名称');
    void sample(String label, int Function(int) exercise, int expected) {
      final values = <int>[];
      for (int i = 0; i < 14; i++) {
        final sw = Stopwatch()..start();
        final result = exercise(i);
        sw.stop();
        expect(result, expected);
        if (i >= 3) values.add(sw.elapsedMicroseconds);
      }
      values.sort();
      // ignore: avoid_print
      print('$label median=${values[5]}us sorted=$values');
    }

    sample('search-changed', (i) => c.search(' 曲目 ${9000 + i} ').length, 1);
    sample('read-after-favorite', (i) {
      c.toggleFavorite(c.current!);
      return c.filtered.length + c.songs.length + c.search('Singer 99').length;
    }, 20032);
    sample('sort-switch', (i) {
      c.setSort(i.isEven ? '歌曲名称' : '艺人名称');
      return c.filtered.length;
    }, 10000);
    final full = jsonEncode(c.snapshot(61000));
    sample(
      'serialize-full',
      (i) => jsonEncode(c.snapshot(61000)).length,
      full.length,
    );
    // ignore: avoid_print
    print('session bytes=${utf8.encode(full).length}');
    c.dispose();
  });
}
