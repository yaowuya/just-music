import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/main.dart';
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
  test('导入时先显示文件名，读取标签后刷新同一查询及排序视图', () async {
    c.setSort('歌曲名称');
    final titles = <String>[];
    c.addListener(() {
      final first = c.filtered.firstOrNull;
      if (first != null) titles.add(first.title);
      c.search('测试艺人');
    });
    await c.importLocal(tree: true);
    expect(titles.first, 'song0');
    expect(titles.last, 'song0 标题');
    expect(c.search('测试艺人'), hasLength(9));
    count = 2;
    await c.importLocal(refresh: c.sources.values.single);
    expect(c.search('测试艺人'), hasLength(2));
    expect(c.filtered, hasLength(2));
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
  group('扫描手机音乐', () {
    var requests = 0;
    var duration = 60000;
    var revision = 1;
    var phoneCount = 2;
    List<Map<String, dynamic>>? phoneRows;
    Completer<void>? gate;
    const storedPath = 'primary:Music/City/song0.mp3';
    const document =
        'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2FCity%2Fsong0.mp3';

    setUp(() {
      requests = 0;
      phoneCount = 2;
      revision = 1;
      duration = 60000;
      gate = null;
      phoneRows = null;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'pickTree') {
          return {
            'tree': tree,
            'name': 'City',
            'tracks': [
              {'uri': document, 'title': 'song0', 'bytes': 1024, 'mtime': 1},
            ],
          };
        }
        if (call.method == 'scanPhone') {
          requests++;
          await gate?.future;
          if (denied) throw PlatformException(code: 'permission');
          return {
            'tracks':
                phoneRows ??
                [
                  for (var i = 0; i < phoneCount; i++)
                    {
                      'uri': 'content://media/external/audio/media/${30 + i}',
                      'documentId': 'primary:Music/City/song$i.mp3',
                      'title': 'song$i',
                      'folder': 'Music/City',
                      'bytes': 1024,
                      'mtime': i == 0 ? revision : 1,
                      'codec': 'MP3',
                    },
                ],
          };
        }
        if (call.method == 'metadata') {
          final batch = call.arguments['tracks'] as List;
          batches.add(batch.length);
          return [
            for (final row in batch)
              {
                'uri': row['uri'],
                'durationMs': duration,
                'title': '${row['title']} 标题',
                'artist': '同一艺人',
                'lyrics': '',
                'art': '',
                'artSource': '自动生成',
              },
          ];
        }
        throw StateError('Unexpected method ${call.method}');
      });
    });

    Future<void> tapScan(WidgetTester tester) async {
      // 面板下方的音源页也包含同名入口，只操作当前可点击的一行。
      final button = find.text('扫描手机音乐').hitTestable();
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> openSources(WidgetTester tester) async {
      // 允许完成提示还在显示时直接切换音源页。
      await tester.tap(find.text('音源').last);
      await tester.pumpAndSettle();
    }

    testWidgets('只在用户点击后请求权限，拒绝后仍可从添加面板重试', (tester) async {
      denied = true;
      await tester.pumpWidget(MyApp(controller: c));
      await tester.pumpAndSettle();
      await openSources(tester);
      expect(requests, 0);
      await tapScan(tester);
      expect(requests, 1);
      expect(c.sources, isEmpty);
      expect(c.importStatus, isNull);
      expect(find.textContaining('权限'), findsWidgets);
      expect(find.text('导入音乐文件夹'), findsOneWidget);
      denied = false;
      await tester.tap(find.byTooltip('添加音乐'));
      await tester.pumpAndSettle();
      await tapScan(tester);
      expect(requests, 2);
      expect(c.songs.length, 2);
      expect(c.tab, 1);
      expect(c.current!.title, 'song0 标题');
      expect(c.playing, isFalse);
      expect(c.recent, isEmpty);
    });

    testWidgets('跨目录授权去重，保留原来的配图、歌词、收藏、歌单和播放进度', (tester) async {
      final old = Track.fromMap({
        'id': keyOf('com.android.externalstorage.documents|$storedPath'),
        'uri': document,
        'title': '已导入',
        'sourceId': 'folder',
        'art': '',
        'lyrics': '[00:00]已导入',
        'manualLyrics': true,
      });
      c.sources['folder'] = Source('folder', 'City', tree: tree);
      c.tracks[old.id] = old;
      c.reconcile();
      c.toggleFavorite(old);
      c.saveList('通勤');
      c.addTo('通勤', old);
      c.recordStart(old);
      c.position.value = 12500;
      await tester.pumpWidget(MyApp(controller: c));
      await tester.pumpAndSettle();
      await openSources(tester);
      await tapScan(tester);
      expect(c.tracks.length, 2);
      expect(c.current, same(old));
      expect(c.position.value, 12500);
      expect(c.favorites.single, old.id);
      expect(c.playlists['通勤'], [old.id]);
      expect(c.recent.single.lyrics, '[00:00]已导入');
      expect(c.songs.last.folder, 'Music/City');
      expect(batches, [1]);
      await openSources(tester);
      await tapScan(tester);
      expect(c.tracks.length, 2);
      expect(batches, [1], reason: '未变化的歌曲不应重新解码');
    });

    testWidgets('重扫仅处理新增和变更的文件，失去授权不丢失已入库歌曲', (tester) async {
      phoneCount = 5;
      await tester.pumpWidget(MyApp(controller: c));
      await tester.pumpAndSettle();
      await openSources(tester);
      await tapScan(tester);
      expect(batches, [4, 1]);
      final first = c.current!;
      c.toggleFavorite(first);
      c.position.value = 41000;
      first.manualLyrics = true;
      first.lyrics = '[00:00]手动';
      revision++;
      phoneCount++;
      duration = 65000;
      await openSources(tester);
      await tapScan(tester);
      expect(c.songs.length, 6);
      expect(batches, [4, 1, 2]);
      expect(c.current!.durationMs, 65000);
      expect(c.current!.lyrics, '[00:00]手动');
      expect(c.favorites.single, first.id);
      expect(c.position.value, 41000);
      denied = true;
      await openSources(tester);
      await tapScan(tester);
      expect(c.tracks.length, 6);
      expect(c.importStatus, isNull);
      expect(c.sources.values.single.problem, contains('权限'));
    });

    test('系统文件选择器已导入同一媒体行时不重复建源，也不改变停用状态', () async {
      phoneCount = 1;
      final existing = Track.fromMap({
        'id': keyOf('com.android.providers.media.documents|audio:30'),
        'sourceId': 'local',
        'uri':
            'content://com.android.providers.media.documents/document/audio%3A30',
        'title': '先前选中的音频',
      });
      c.sources['local'] = Source('local', '本地音乐', enabled: false);
      c.tracks[existing.id] = existing;
      await c.scanPhone();
      expect(c.tracks.values.single, same(existing));
      expect(c.sources.keys, ['local']);
      expect(c.songs, isEmpty);
      expect(batches, isEmpty);
    });

    test('同一批次重复返回一行时只入库和解码一次', () async {
      final row = <String, dynamic>{
        'uri': 'content://media/external/audio/media/30',
        'documentId': storedPath,
        'title': 'song0',
        'bytes': 1024,
        'mtime': 1,
      };
      phoneRows = [row, row];
      await c.scanPhone();
      expect(c.songs, hasLength(1));
      expect(batches, [1]);
    });

    test('手机音乐权限撤销后，重新授权同一目录可恢复原曲目', () async {
      phoneCount = 1;
      await c.scanPhone();
      final old = c.songs.single;
      c.toggleFavorite(old);
      c.recordStart(old);
      denied = true;
      await c.scanPhone();
      await c.importLocal(tree: true);
      expect(c.songs.single.location, document);
      expect(c.current!.id, old.id);
      expect(c.favorites.single, old.id);
      expect(c.recent.single.uri, document);
    });

    for (final reversed in [false, true]) {
      test('手机音乐改名后旧路径被复用，收藏跟随原媒体行（反序：$reversed）', () async {
        phoneCount = 1;
        await c.scanPhone();
        final original = c.current!;
        c.toggleFavorite(original);
        final renamed = <String, dynamic>{
          'uri': original.uri,
          'documentId': 'primary:Music/City/renamed.mp3',
          'title': 'renamed',
          'folder': 'Music/City',
          'bytes': 1024,
          'mtime': 1,
        };
        final replacement = {
          ...renamed,
          'uri': 'content://media/external/audio/media/31',
          'documentId': storedPath,
          'title': 'song0',
        };
        phoneRows = reversed ? [replacement, renamed] : [renamed, replacement];
        await c.scanPhone();
        expect(c.songs, hasLength(2));
        expect(c.resolve(c.favorites).single.uri, original.uri);
        expect(c.current!.title, 'renamed 标题');
        final newSong = c.songs.singleWhere((t) => t.uri == replacement['uri']);
        expect(newSong.id, isNot(original.id));
        final saved = c.snapshot(0);
        final records = c.tracks.values.map((t) => t.toMap()).toList();
        c.dispose();
        c = MusicController()..restore(saved, records);
        await c.scanPhone();
        await c.importLocal(tree: true);
        expect(c.songs, hasLength(2));
        expect(c.tracks[newSong.id]!.uri, document);
        expect(c.resolve(c.favorites).single.uri, original.uri);
      });
    }

    test('权限恢复后即使系统曲库为空也清除旧的拒绝提示', () async {
      await c.scanPhone();
      denied = true;
      await c.scanPhone();
      expect(c.sources.values.single.problem, contains('权限'));
      denied = false;
      phoneCount = 0;
      await c.scanPhone();
      expect(c.sources.values.single.problem, isEmpty);
      expect(c.tracks.length, 2);
    });

    testWidgets('没有可用歌曲时不创建空音源；同一时间只发起一次扫描', (tester) async {
      gate = Completer<void>();
      phoneCount = 0;
      await tester.pumpWidget(MyApp(controller: c));
      await tester.pumpAndSettle();
      await openSources(tester);
      final scan = find.text('扫描手机音乐');
      expect(scan, findsOneWidget);
      await tester.tap(scan);
      await tester.pump();
      expect(c.importStatus, contains('扫描'));
      await tester.tap(scan);
      await tester.pump();
      expect(requests, 1);
      gate!.complete();
      await tester.pumpAndSettle();
      expect(c.importStatus, isNull);
      expect(c.sources, isEmpty);
      expect(c.current, isNull);
      expect(find.textContaining('未找到'), findsWidgets);
    });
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
