import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/model.dart';
import 'package:just_music/store.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.tekartik.sqflite');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final originalFactory = databaseFactoryOrNull;
  late Map<int, Object?> sessions;
  bool failNextBatch = false;
  final storedTracks = <String, String>{};

  setUpAll(() => databaseFactory = databaseFactorySqflitePlugin);
  tearDownAll(() => databaseFactory = originalFactory);
  setUp(() {
    failNextBatch = false;
    storedTracks.clear();
    sessions = {
      1: jsonEncode({
        'sources': [
          {'id': 'local', 'name': '本地音乐'},
        ],
        'queue': ['b', 'a'],
        'playlists': {
          '歌单': ['a'],
        },
        'current': 'a',
        'position': 12000,
      }),
    };
    // 仅模拟 sqflite 的原生端，读写仍经过公开的 CatalogStore 和 sqflite 接口。
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getDatabasesPath':
          return Directory.current.path;
        case 'openDatabase':
          return 1;
        case 'execute':
          return null;
        case 'insert':
        case 'batch':
          final batch = call.method == 'batch';
          // 模拟比单条进度写入更慢的全量事务。
          if (batch) await Future<void>.delayed(Duration.zero);
          if (batch && failNextBatch) {
            failNextBatch = false;
            throw PlatformException(code: 'sqlite_error', message: 'disk full');
          }
          final operations = batch
              ? call.arguments['operations'] as List
              : [call.arguments];
          for (final op in operations) {
            final sql = op['sql'] as String;
            final args = op['arguments'] as List;
            if (sql.startsWith('INSERT OR REPLACE INTO session')) {
              sessions[args.first as int] = args.last;
            } else if (sql.startsWith('INSERT OR IGNORE INTO tracks')) {
              storedTracks.putIfAbsent(
                args.first as String,
                () => args.last as String,
              );
            } else if (sql.startsWith('UPDATE tracks SET data=')) {
              storedTracks[args.last as String] = args.first as String;
            } else if (sql.startsWith('DELETE FROM session')) {
              sessions.remove(args.single);
            } else {
              throw UnsupportedError(sql);
            }
          }
          return batch ? [] : 1;
        case 'query':
          final sql = call.arguments['sql'] as String;
          if (sql == 'PRAGMA user_version') {
            return [
              {'user_version': 1},
            ];
          }
          if (sql.contains('FROM session')) {
            return [
              for (final row in sessions.entries)
                {'id': row.key, 'data': row.value},
            ];
          }
          if (sql.contains('FROM tracks')) {
            return [
              for (final id in ['a', 'b'])
                {
                  'data': jsonEncode({
                    'id': id,
                    'sourceId': 'local',
                    'uri': 'content://test/$id',
                    'durationMs': 60000,
                  }),
                },
            ];
          }
      }
      throw UnsupportedError(call.toString());
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<Library> reopen() async {
    final library = Library();
    await CatalogStore.open(library);
    return library;
  }

  test('仅含 v1 全量快照的会话保留曲目和进度', () async {
    final library = await reopen();
    expect(library.current?.id, 'a');
    expect(library.restoredMs, 12000);
  });

  test('同曲的最新进度覆盖快照位置，队列和歌单仍来自快照', () async {
    sessions = {2: '{"current":"a","position":5500}', ...sessions};
    final library = await reopen();
    expect(library.restoredMs, 5500);
    expect(library.order.ids, ['b', 'a']);
    expect(library.playlists['歌单'], ['a']);
  });

  test('异曲进度不能改变快照的选曲或位置', () async {
    sessions[2] = '{"current":"b","position":30000}';
    final library = await reopen();
    expect(library.current?.id, 'a');
    expect(library.restoredMs, 12000);
  });

  test('队列校正换曲后不能套用原曲或替补曲的进度', () async {
    final snapshot = jsonDecode(sessions[1] as String) as Map;
    snapshot['current'] = 'missing';
    sessions[1] = jsonEncode(snapshot);
    for (final id in ['missing', 'b']) {
      sessions[2] = jsonEncode({'current': id, 'position': 30000});
      final library = await reopen();
      expect(library.current?.id, 'b');
      expect(library.restoredMs, 0);
    }
  });

  test('损坏或越界的进度不妨碍恢复原快照', () async {
    for (final bad in [
      '{',
      '[]',
      'null',
      '{"position":5000}',
      '{"current":"a"}',
      '{"current":"a","position":"5"}',
      '{"current":"a","position":1.5}',
      '{"current":"a","position":-1}',
      '{"current":"a","position":60001}',
      123,
    ]) {
      sessions[2] = bad;
      final library = await reopen();
      expect(library.restoredMs, 12000, reason: '$bad');
    }
  });

  test('周期保存只写当前曲目和毫秒进度，不改写全量快照', () async {
    final snapshot = sessions[1];
    final store = await CatalogStore.open(Library());
    await store.writeProgress(25000);
    await store.writeProgress(0);
    expect(sessions[1], snapshot);
    expect(jsonDecode(sessions[2] as String), {'current': 'a', 'position': 0});
    expect((await reopen()).restoredMs, 0);
  });

  test('万首队列周期写入仍小于 100 字节，不重写曲库', () async {
    final library = Library();
    final store = await CatalogStore.open(library);
    final ids = List.generate(10000, (i) => i.toString().padLeft(32, '0'));
    library.order.replace(ids, ids.last);
    await store.write(0);
    final snapshot = sessions[1] as String;
    await store.writeProgress(61000);
    final progress = sessions[2] as String;
    final fullBytes = utf8.encode(snapshot).length;
    final progressBytes = utf8.encode(progress).length;
    expect(sessions[1], same(snapshot));
    expect(fullBytes, greaterThan(350000));
    expect(progressBytes, lessThan(100));
    expect(jsonDecode(progress)['position'], 61000);
    // ignore: avoid_print
    print(
      '10k queue: snapshot=$fullBytes bytes, progress=$progressBytes bytes (JSON only)',
    );
  });

  test('全量保存时一并清除同曲旧进度，重新打开以快照为准', () async {
    sessions[2] = '{"current":"a","position":30000}';
    final library = Library();
    final store = await CatalogStore.open(library);
    await store.write(0);
    expect((await reopen()).restoredMs, 0);
    expect(sessions.containsKey(2), isFalse);
  });

  test('快照写失败后下一次周期保存重试最新歌单，成功后回到小记录', () async {
    final library = Library();
    final store = await CatalogStore.open(library);
    library.saveList('Night');
    failNextBatch = true;
    await expectLater(store.write(2000), throwsA(isA<Exception>()));
    library.addTo('Night', library.current!);
    await store.writeProgress(5500);
    final restored = await reopen();
    expect(restored.playlists['Night'], ['a']);
    expect(restored.restoredMs, 5500);
    expect(sessions.containsKey(2), isFalse);
    await store.writeProgress(10500);
    expect(jsonDecode(sessions[2] as String)['position'], 10500);
  });

  test('批量写入失败后重试采用最新曲目，不把旧标签覆盖回去', () async {
    final library = Library();
    final store = await CatalogStore.open(library);
    final original = library.current!;
    failNextBatch = true;
    await expectLater(store.write(1000, [original]), throwsA(isA<Exception>()));
    expect(storedTracks, isEmpty);
    library.tracks[original.id] = Track.fromMap({
      ...original.toMap(),
      'title': 'New title',
    });
    await store.writeProgress(6000);
    expect(jsonDecode(storedTracks[original.id]!)['title'], 'New title');
    expect((await reopen()).restoredMs, 6000);
  });

  test('未等待上次落盘就切歌时，保留调用时的快照和新曲最新进度', () async {
    final library = Library();
    final store = await CatalogStore.open(library);
    final previous = store.writeProgress(45000);
    library.order.choose('b');
    final change = store.write(0);
    final next = store.writeProgress(5000);
    library.playlists.clear();
    library.order.replace(['a'], 'a');
    await Future.wait([previous, change, next]);

    final restored = await reopen();
    expect(restored.current?.id, 'b');
    expect(restored.restoredMs, 5000);
    expect(restored.playlists['歌单'], ['a']);
  });

  test('只有进度记录时不能将其当作全量快照', () async {
    sessions = {2: '{"current":"a","position":30000}'};
    final library = await reopen();
    expect(library.current, isNull);
    expect(library.restoredMs, 0);
  });
}
