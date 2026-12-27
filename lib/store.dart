import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'model.dart';

/// 曲目分批保存。正常播放只写入进度，完整保存失败后下次补写最新快照。
class CatalogStore {
  CatalogStore._(this._db, this._library);
  final Database _db;
  final Library _library;
  // 非 null 表示需要重试；空集合表示仅会话未落盘。不保留旧曲目对象或旧进度。
  Set<String>? _retry;

  /// 打开或创建曲库数据库，按入库顺序将曲目和上次会话恢复到空的 [library] 中。
  static Future<CatalogStore> open(Library library) async {
    final db = await openDatabase(
      '${await getDatabasesPath()}/collection.db',
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE tracks(id TEXT PRIMARY KEY, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE session(id INTEGER PRIMARY KEY, data TEXT NOT NULL)',
        );
      },
    );
    final rows = await db.query('session', where: 'id IN (1, 2)');
    final state = {for (final row in rows) row['id']: row['data']};
    final session = state[1] == null
        ? {}
        : jsonDecode(state[1] as String) as Map;
    final tracks = await db.query(
      'tracks',
      columns: ['data'],
      orderBy: 'rowid',
    );
    library.restore(
      session,
      tracks.map((row) => jsonDecode(row['data'] as String) as Map),
    );
    final current = library.current;
    if (current != null && current.id == session['current']) {
      library.restoredMs = _progressMs(state[2], current) ?? library.restoredMs;
    }
    return CatalogStore._(db, library);
  }

  // 独立进度可能缺失或损坏，此时保留 v1 快照里的位置。
  static int? _progressMs(Object? data, Track current) {
    if (data is! String || current.id.isEmpty) return null;
    try {
      final progress = jsonDecode(data);
      if (progress is! Map || progress['current'] != current.id) return null;
      final ms = progress['position'];
      if (ms is! int || ms < 0) return null;
      if (current.durationMs > 0 && ms > current.durationMs) return null;
      return ms;
    } on FormatException {
      return null;
    }
  }

  /// 两条写入路径都在首次 await 前完成编码并提交到同一 sqflite 连接。
  /// 失败后借用下一次保存机会，不额外启动循环或重放过时的快照。
  Future<void> writeProgress(int position) async {
    if (_retry != null) return write(position);
    final current = _library.order.current;
    if (current == null) return;
    await _db.insert('session', {
      'id': 2,
      'data': jsonEncode({'current': current, 'position': position}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 在同一事务中写入会话和曲目并清除旧进度。曲目原位更新以保留 rowid 顺序。
  Future<void> write(int position, [Iterable<Track> tracks = const []]) async {
    final retry = _retry;
    final edits = <String, Track>{
      for (final id in retry ?? const <String>{}) id: ?_library.tracks[id],
      for (final t in tracks) t.id: t,
    };
    final batch = _db.batch();
    for (final track in edits.values) {
      final data = jsonEncode(track.toMap());
      batch.rawInsert('INSERT OR IGNORE INTO tracks(id,data) VALUES(?,?)', [
        track.id,
        data,
      ]);
      batch.rawUpdate('UPDATE tracks SET data=? WHERE id=?', [data, track.id]);
    }
    batch.insert('session', {
      'id': 1,
      'data': jsonEncode(_library.snapshot(position)),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    batch.delete('session', where: 'id = ?', whereArgs: [2]);
    try {
      await batch.commit(noResult: true);
      // 只清理提交前已知的失败；等待期间失败的其他事务仍要补写。
      if (identical(_retry, retry)) _retry = null;
    } catch (_) {
      _retry = {...?_retry, ...edits.keys};
      rethrow;
    }
  }
}
