part of 'controller.dart';

/// 将本地文件和网络音源合并到曲库，同一时间只允许一次音源导入或同步。
extension MusicImports on MusicController {
  /// URI grants live with Android. A tree URI and an individually picked file
  /// can refer to the same provider document, so index its document ID once.
  String _fileId(String text) {
    final uri = Uri.parse(text), parts = uri.pathSegments;
    if (parts.length > 1 && parts[parts.length - 2] == 'document') {
      return keyOf('${uri.authority}|${parts.last}');
    }
    return keyOf(text);
  }

  /// 按 [tree] 选择目录或文件，传入 [refresh] 时直接重扫目录，[reselect] 沿用原音源 ID。
  /// 先保存文件索引，再分批补齐标签。仅目录扫描会将本次缺失的曲目标为不可用。
  Future<void> importLocal({
    bool tree = false,
    Source? refresh,
    Source? reselect,
  }) async {
    if (importStatus != null) {
      notice('请等待本次导入完成');
      return;
    }
    importStatus = '正在读取文件';
    changed();
    try {
      final result = await files.invokeMapMethod<String, dynamic>(
        refresh != null
            ? 'rescan'
            : tree
            ? 'pickTree'
            : 'pickFiles',
        {'tree': refresh?.tree},
      );
      if (result == null) return;
      final root = result['tree'] as String? ?? '';
      final sourceId =
          refresh?.id ?? reselect?.id ?? (root.isEmpty ? 'local' : keyOf(root));
      final raw = (result['tracks'] as List)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (raw.isEmpty && refresh == null) {
        notice('没有找到可导入的音频');
        return;
      }
      final existing = sources[sourceId];
      final source =
          existing ??
          Source(
            sourceId,
            root.isEmpty ? '本地音乐' : result['name'] as String,
            tree: root,
          );
      source
        ..problem = ''
        ..enabled = true
        ..tree = root
        ..synced = DateTime.now().millisecondsSinceEpoch;
      final edits = <Track>[];
      final rows = <String, Map<String, dynamic>>{};
      int added = 0;
      for (final m in raw) {
        final id = _fileId(m['uri']);
        final old = tracks[id];
        if (old != null &&
            old.sourceId != sourceId &&
            old.available &&
            enabled(old)) {
          continue;
        }
        rows[id] = m;
        if (old == null) added++;
        if (old != null &&
            old.available &&
            old.bytes == m['bytes'] &&
            old.mtime == m['mtime'] &&
            old.uri == m['uri']) {
          continue;
        }
        final track = Track.fromMap({
          ...m,
          'id': id,
          'sourceId': sourceId,
          'added': old?.added,
          'manualLyrics': old?.manualLyrics,
          'lyrics': old?.manualLyrics == true ? old?.lyrics : '',
          'durationMs': old?.durationMs,
        });
        tracks[id] = track;
        edits.add(track);
      }
      if (rows.isEmpty && existing == null) {
        notice('所选歌曲已在曲库中');
        return;
      }
      sources[sourceId] = source;
      if (root.isNotEmpty) {
        for (final old in tracks.values.where(
          (t) => t.sourceId == sourceId && !rows.containsKey(t.id),
        )) {
          old.available = false;
          edits.add(old);
        }
      }
      final before = current;
      reconcile();
      if (before != null && before != current && before.id != current?.id) {
        await _resetPlayback();
      }
      if (edits.isNotEmpty && before == null) {
        order.replace(songs.map((e) => e.id), current?.id);
      }
      browseSource(null);
      var persisted = await save(edits);
      final records = rows.entries.toList();
      final pending = <Track>[];
      var skipped = 0;
      for (int from = 0; from < records.length; from += 4) {
        final batch = records.skip(from).take(4);
        final results = await files.invokeListMethod<dynamic>('metadata', {
          'tracks': batch.map((e) => e.value).toList(),
        });
        for (final result in results ?? []) {
          final data = Map<String, dynamic>.from(result);
          final id = _fileId(data['uri']);
          final t = tracks[id];
          if (t == null || t.sourceId != sourceId || !t.available) continue;
          if (data['durationMs'] == 0) skipped++;
          final updated = Track.fromMap({
            ...t.toMap(),
            ...data,
            if (t.manualLyrics) 'lyrics': t.lyrics,
          });
          tracks[id] = updated;
          pending.add(updated);
          if (_active == id) _service?.describe(updated);
        }
        if (from == 0 || pending.length >= 64 || from + 4 >= records.length) {
          importStatus =
              '读取标签 ${min(records.length, from + 4)} / ${records.length}';
          changed();
          if (!await save(pending)) persisted = false;
          pending.clear();
        }
      }
      if (!persisted) return;
      notice(
        '新增 $added 首，已索引 ${records.length} 首${skipped > 0 ? '，$skipped 首需检查格式' : ''}',
      );
    } on PlatformException catch (e) {
      final msg = e.code == 'permission'
          ? '目录授权已失效，请重新选择'
          : '读取文件失败，请检查格式和访问权限';
      (refresh ?? reselect)?.problem = msg;
      notice(msg);
    } catch (e) {
      debugPrint('导入异常 ${e.runtimeType}');
      notice('导入中断，已读取的曲目仍可使用');
    } finally {
      importStatus = null;
      changed();
    }
  }

  /// 同步 HTTPS 直链或 M3U 列表，成功返回 null，失败返回提示。刷新时保留已下载的下架曲目。
  Future<String?> addNetwork(
    String text,
    String label, {
    Source? refresh,
  }) async {
    if (importStatus != null) return '请等待本次导入完成';
    final url = text.trim();
    importStatus = '正在连接音源';
    changed();
    try {
      final data = await fetchSource(url);
      if (data.isEmpty) return '没有可用的歌曲';
      final sourceId = refresh?.id ?? keyOf(url);
      final name = label.trim().isEmpty ? Uri.parse(url).host : label.trim();
      final source = sources.putIfAbsent(
        sourceId,
        () => Source(sourceId, name, url: url),
      );
      source
        ..name = name
        ..enabled = true
        ..problem = ''
        ..synced = DateTime.now().millisecondsSinceEpoch;
      final edits = <String, Track>{};
      for (final item in data) {
        final id = keyOf('$sourceId|${item['uri']}');
        final old = tracks[id];
        final t = Track.fromMap({
          ...?old?.toMap(),
          ...item,
          'sourceId': sourceId,
          'id': id,
          'available': true,
          if (old != null && old.durationMs > 0) 'durationMs': old.durationMs,
        });
        tracks[id] = t;
        edits[id] = t;
      }
      final count = edits.length;
      for (final t in tracks.values.where(
        (e) =>
            e.sourceId == sourceId &&
            !edits.containsKey(e.id) &&
            e.local.isEmpty,
      )) {
        t.available = false;
        edits[t.id] = t;
      }
      final before = order.current;
      reconcile();
      if (before != null && before != order.current) await _resetPlayback();
      browseSource(sourceId);
      if (!await save(edits.values)) return '音源已读取，但未能保存到曲库';
      notice('已同步 $count 首歌曲');
      return null;
    } on FormatException catch (e) {
      refresh?.problem = '链接无效，请检查音源';
      return e.message;
    } catch (_) {
      refresh?.problem = '连接失败，请重试';
      return '无法连接音源，请检查网络、链接或访问权限';
    } finally {
      importStatus = null;
      changed();
    }
  }

  /// 将网络音频下载到应用私有目录，同一曲目的并发请求只执行一次。完成后更新库中的最新记录。
  Future<void> download(Track t) async {
    if (!downloading.add(t.id)) return;
    changed();
    try {
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}/offline',
      );
      await dir.create(recursive: true);
      final extension = t.codec.toLowerCase().replaceAll(
        RegExp('[^a-z0-9]'),
        '',
      );
      final target = File(
        '${dir.path}/${t.id}.${extension.isEmpty ? 'audio' : extension}',
      );
      await downloadAudio(
        Uri.parse(t.uri),
        target,
        onProgress: (bytes, total) {
          final label = total > 0
              ? '正在下载 ${bytes * 100 ~/ total}%'
              : '正在下载 ${(bytes / 1048576).toStringAsFixed(1)} MiB';
          if (downloadProgress.value[t.id] != label) {
            downloadProgress.value = {...downloadProgress.value, t.id: label};
          }
        },
      );
      final song = markDownloaded(t.id, target.path);
      if (!await save([song])) return;
      notice('已下载，可离线播放');
    } catch (_) {
      notice('下载失败，请检查网络或存储空间');
    } finally {
      downloading.remove(t.id);
      downloadProgress.value = {...downloadProgress.value}..remove(t.id);
      changed();
    }
  }

  /// 选择含时间标签的 LRC 歌词并标为手动导入，后续扫描会保留这份歌词。
  Future<void> importLyrics(Track track) async {
    try {
      final text = await files.invokeMethod<String>('pickLyrics');
      if (text == null) return;
      if (!RegExp(r'\[\d+:\d\d').hasMatch(text)) {
        notice('未找到 LRC 时间标签');
        return;
      }
      final song = tracks[track.id] ?? track;
      song
        ..lyrics = text
        ..manualLyrics = true;
      changed();
      if (!await save([song])) return;
      notice('歌词已导入');
    } catch (_) {
      notice('无法读取歌词文件，请使用 LRC 格式');
    }
  }
}
