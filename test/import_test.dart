import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MusicController c;
  const tree = 'content://provider/tree/Music';
  final batches = <int>[];
  bool denied = false;
  int count = 9;
  setUp(() {
    c = MusicController();
    batches.clear();
    denied = false;
    count = 9;
    messenger.setMockMethodCallHandler(files, (call) async {
      switch (call.method) {
        case 'pickTree':
        case 'rescan':
        case 'pickFiles':
          if (denied) throw PlatformException(code: 'permission');
          final single = call.method == 'pickFiles';
          return {
            'tree': single ? '' : tree,
            'name': 'Music',
            'tracks': [
              for (int n = 0; n < (single ? 1 : count); n++)
                {
                  'uri':
                      '${single ? 'content://provider' : tree}/document/Music%2Fsong$n.mp3',
                  'bytes': 42,
                  'mtime': 829,
                  'title': 'song$n',
                  'folder': '',
                  'codec': 'MP3',
                },
            ],
          };
        case 'metadata':
          final batch = call.arguments['tracks'] as List;
          batches.add(batch.length);
          return [
            for (final m in batch)
              {
                'uri': m['uri'],
                'durationMs': 152000,
                'title': '${m['title']} 标题',
                'artist': '测试艺人',
                'lyrics': '[00:00.00]默认',
              },
          ];
        case 'pickLyrics':
          return '[01:00]导入歌词';
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(files, null);
    c.dispose();
  });
  test('存储不可用时导入歌词不报告持久化成功', () async {
    final song = Track.fromMap({
      'id': 'song',
      'uri': 'content://music/1',
      'sourceId': 'local',
    });
    final notices = <String>[];
    final subscription = c.notices.stream.listen(notices.add);
    await c.importLyrics(song);
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
    expect(notices, isNot(contains('歌词已导入')));
    expect(notices, contains(contains('保存')));
  });
  test('一次可见全部文件，按四首一批补全，列表与目录重复导入去重', () async {
    await c.importLocal(tree: true);
    expect(batches, [4, 4, 1]);
    expect(c.songs.length, 9);
    expect(c.current!.title, 'song0 标题');
    expect(c.recent, isEmpty);
    expect(c.playing, isFalse);
    final source = c.sources.values.first;
    c.toggleFavorite(c.current!);
    await c.importLyrics(c.current!);
    await c.importLocal(refresh: source);
    await c.importLocal();
    expect(c.songs.length, 9);
    expect(c.current!.lyrics, '[01:00]导入歌词');
    expect(c.favorites.contains(c.current!.id), true);
    expect(c.sources.length, 1, reason: '重复导入不创建 0 首的音源');
  });
  test('权限失效保留索引，再授权后回到原来的收藏', () async {
    await c.importLocal(tree: true);
    final source = c.sources.values.single;
    c.toggleFavorite(c.current!);
    denied = true;
    await c.importLocal(refresh: source);
    expect(c.songs.length, 9);
    expect(source.problem, contains('授权'));
    denied = false;
    count = 0;
    await c.importLocal(refresh: source);
    expect(c.current, isNull);
    expect(c.songs, isEmpty);
    count = 9;
    await c.importLocal(refresh: source);
    expect(source.problem, isEmpty);
    expect(c.favorites.single, c.current!.id);
  });
  test('一万首索引快照与检索保留稳定 ID，按来源过滤和恢复', () {
    final sw = Stopwatch()..start();
    c.sources['test'] = Source('test', '独立曲库');
    for (int n = 0; n < 10000; n++) {
      final song = Track.fromMap({
        'uri': 'content://local/$n',
        'sourceId': 'test',
        'title': '曲目 $n',
        'folder': '目录 ${n % 100}',
        'artist': '艺人 ${n % 1000}',
      });
      c.tracks[song.id] = song;
    }
    c.reconcile();
    final build = sw.elapsedMilliseconds;
    sw.reset();
    expect(c.search(' 曲目 9999 ').single.title, '曲目 9999');
    final search = sw.elapsedMilliseconds;
    sw.reset();
    final restored = Library()
      ..restore(c.snapshot(61000), c.tracks.values.map((t) => t.toMap()));
    expect(restored.queue.length, 10000);
    expect(restored.restoredMs, 61000);
    expect(restored.current?.id, c.current?.id);
    // ignore: avoid_print
    print(
      '10k synthetic index ${build}ms, search ${search}ms, restore ${sw.elapsedMilliseconds}ms (host tester)',
    );
  });
}
