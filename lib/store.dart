import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'model.dart';

/// Track payloads are updated in batches. Playback checkpoints never rewrite artwork or lyrics.
class CatalogStore {
  CatalogStore._(this._db);
  final Database _db;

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
    final state = await db.query('session', limit: 1);
    final tracks = await db.query(
      'tracks',
      columns: ['data'],
      orderBy: 'rowid',
    );
    library.restore(
      state.isEmpty ? {} : jsonDecode(state.first['data'] as String),
      tracks.map((row) => jsonDecode(row['data'] as String) as Map),
    );
    return CatalogStore._(db);
  }

  /// 将会话和传入的曲目放在同一事务中提交。已有曲目原位更新，以保留按 rowid 恢复的顺序。
  Future<void> write(
    Map<String, dynamic> session, [
    Iterable<Track> tracks = const [],
  ]) async {
    final batch = _db.batch();
    for (final track in tracks) {
      final data = jsonEncode(track.toMap());
      batch.rawInsert('INSERT OR IGNORE INTO tracks(id,data) VALUES(?,?)', [
        track.id,
        data,
      ]);
      batch.rawUpdate('UPDATE tracks SET data=? WHERE id=?', [data, track.id]);
    }
    batch.insert('session', {
      'id': 1,
      'data': jsonEncode(session),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await batch.commit(noResult: true);
  }
}
