part of 'controller.dart';

/// 系统媒体库单独管理，避免重新扫描时覆盖用户手动授权的文件和目录。
const phoneSourceId = 'phone';

/// 将本地文件和网络音源合并到曲库，同一时间只允许一次音源导入或同步。
extension MusicImports on MusicController {
  /// 同一文件的单选和目录授权 URI 不同，但文档提供方和文档 ID 相同。
  String _fileId(String text) {
    final uri = Uri.parse(text), parts = uri.pathSegments;
    if (parts.length > 1 && parts[parts.length - 2] == 'document') {
      return keyOf('${uri.authority}|${parts.last}');
    }
    return keyOf(text);
  }

  /// 通过系统「音频」分类选中的文档使用 audio:行号，不使用存储卷路径。
  String? _mediaRow(String text) {
    if (text.startsWith('content://media/')) {
      final parts = Uri.parse(text).pathSegments;
      if (parts.length == 4 && parts[1] == 'audio' && parts[2] == 'media') {
        return parts.last;
      }
    } else if (text.startsWith(
      'content://com.android.providers.media.documents/',
    )) {
      final document = Uri.parse(text).pathSegments.lastOrNull;
      if (document != null && document.startsWith('audio:')) {
        return document.substring(6);
      }
    }
    return null;
  }

  /// 仅在用户主动点击时调用 Android 媒体库。授权失败不清空已有曲库。
  Future<void> scanPhone() => _importLocal('scanPhone', sources[phoneSourceId]);

  /// 按 [tree] 选择目录或文件，传入 [refresh] 时直接重扫目录，[reselect] 沿用原音源 ID。
  Future<void> importLocal({
    bool tree = false,
    Source? refresh,
    Source? reselect,
  }) => _importLocal(
    refresh != null
        ? 'rescan'
        : tree
        ? 'pickTree'
        : 'pickFiles',
    refresh ?? reselect,
  );

  Future<void> _importLocal(String method, Source? previous) async {
    if (importStatus != null) {
      notice('请等待本次导入完成');
      return;
    }
    final phone = method == 'scanPhone';
    importStatus = phone ? '正在扫描手机音乐…' : '正在读取文件';
    changed();
    try {
      final result = await files.invokeMapMethod<String, dynamic>(
        method,
        method == 'rescan' ? {'tree': previous!.tree} : null,
      );
      if (result == null) return;
      final root = result['tree'] as String? ?? '';
      final sourceId =
          previous?.id ??
          (phone
              ? phoneSourceId
              : root.isEmpty
              ? 'local'
              : keyOf(root));
      final raw = result['tracks'] as List;
      if (raw.isEmpty && method != 'rescan') {
        // 空结果也表示读取授权已成功；不因媒体库暂时未索引而移除旧曲目。
        if (phone) previous?.problem = '';
        notice(phone ? '未找到手机音乐，可尝试导入音乐文件夹' : '没有找到可导入的音频');
        return;
      }
      final existing = sources[sourceId];
      final source =
          existing ??
          Source(
            sourceId,
            phone
                ? '手机音乐'
                : root.isEmpty
                ? '本地音乐'
                : result['name'] as String,
            tree: root,
          );
      source
        ..problem = ''
        ..enabled = true
        ..tree = root
        ..synced = DateTime.now().millisecondsSinceEpoch;
      await _mergeLocal(source, raw);
    } on PlatformException catch (e) {
      final message = switch (e.code) {
        'permission' when phone => '未获得音乐读取权限，请在系统设置中允许，或手动导入文件夹',
        'permission' => '目录授权已失效，请重新选择',
        'busy' => '请先完成当前选择',
        _ => phone ? '扫描手机音乐失败，请稍后重试' : '读取文件失败，请检查格式和访问权限',
      };
      if (e.code != 'busy') {
        (phone ? sources[phoneSourceId] : previous)?.problem = message;
      }
      notice(message);
    } catch (e) {
      debugPrint('导入异常 ${e.runtimeType}');
      notice('导入中断，已读取的曲目仍可使用');
    } finally {
      importStatus = null;
      changed();
    }
  }

  /// 媒体行在改名时可以保持不变。先保留整批仍在的行号，防止复用旧路径的新文件抢走原曲目的收藏。
  ({Map<String, String> media, Map<String, String> documents}) _localIndex(
    List raw,
    bool phone,
  ) {
    final media = <String, String>{};
    final documents = <String, String>{};
    for (final track in tracks.values) {
      final row = _mediaRow(track.uri);
      if (row != null) media[row] = track.id;
      documents[track.documentKey ?? track.id] = track.id;
    }
    if (phone) {
      for (final item in raw) {
        final matched = tracks[media[_mediaRow(item['uri'])]];
        if (matched != null) {
          documents.remove(matched.documentKey ?? matched.id);
        }
      }
    }
    return (media: media, documents: documents);
  }

  /// 先展示索引，再读取标签。系统扫描只增量更新自己的记录，不能把未扫描到的授权目录标为失效。
  Future<void> _mergeLocal(Source source, List raw) async {
    final sourceId = source.id;
    final phone = sourceId == phoneSourceId;
    final index = _localIndex(raw, phone);
    final edits = <Track>[];
    final rows = <String, Map<String, dynamic>>{};
    var added = 0;
    for (final item in raw) {
      final m = Map<String, dynamic>.from(item);
      final uri = m['uri'] as String;
      final document = m['documentId'] as String?;
      final pathKey = document == null || document.isEmpty
          ? _fileId(uri)
          : keyOf('com.android.externalstorage.documents|$document');
      // 新分配的键也要立即登记，避免同一批中的重复记录被当作路径冲突。
      final mediaRow = _mediaRow(uri);
      final id =
          index.media[mediaRow] ??
          index.documents.putIfAbsent(
            pathKey,
            () => tracks.containsKey(pathKey) ? keyOf(uri) : pathKey,
          );
      if (mediaRow != null) index.media[mediaRow] = id;
      final old = tracks[id];
      // 显式授权的文件或目录可替换已失效的手机读取权限，后台标签读取和播放都用新 URI。
      if (old != null &&
          old.sourceId != sourceId &&
          old.available &&
          (phone || (old.sourceId != phoneSourceId && enabled(old)))) {
        continue;
      }
      final sameFile =
          old != null &&
          old.available &&
          (old.documentKey ?? old.id) == pathKey &&
          old.bytes == m['bytes'] &&
          old.mtime == m['mtime'] &&
          old.uri == uri;
      // 手动导入的同名封面和 LRC 可能单独变化，只有手机增量扫描才跳过已读标签。
      if (phone && sameFile && old.durationMs > 0) continue;
      rows[id] = m;
      if (sameFile) continue;
      if (old == null) added++;
      final track = Track.fromMap({
        ...m,
        'id': id,
        if (pathKey != id) 'documentKey': pathKey,
        'sourceId': sourceId,
        'added': old?.added,
        'manualLyrics': old?.manualLyrics,
        'lyrics': old?.manualLyrics == true ? old?.lyrics : '',
        'durationMs': phone ? 0 : old?.durationMs,
      });
      tracks[id] = track;
      edits.add(track);
    }
    if (rows.isEmpty && !sources.containsKey(sourceId)) {
      if (phone) browseSource(null);
      notice(phone ? '扫描完成，新增 0 首，歌曲已在曲库中' : '所选歌曲已在曲库中');
      return;
    }
    sources[sourceId] = source;
    if (source.tree.isNotEmpty) {
      for (final old in tracks.values.where(
        (t) => t.sourceId == sourceId && !rows.containsKey(t.id),
      )) {
        old.available = false;
        edits.add(old);
      }
    }
    final before = current;
    reconcile();
    if (before != null && before.id != current?.id) await _resetPlayback();
    browseSource(null);
    final indexed = await save(edits);
    final result = await _readTags(sourceId, rows);
    if (!indexed || !result.persisted) return;
    final summary = phone
        ? '扫描完成，发现 ${raw.length} 首，新增 $added 首'
        : '新增 $added 首，已索引 ${rows.length} 首';
    notice(result.skipped == 0 ? summary : '$summary，${result.skipped} 首需检查格式');
  }

  /// 平台只回传媒体 URI，使用本批请求的 ID 更新记录，避免把扫描曲目当作另一个文件。
  Future<({bool persisted, int skipped})> _readTags(
    String sourceId,
    Map<String, Map<String, dynamic>> rows,
  ) async {
    final records = rows.entries.toList();
    final pending = <Track>[];
    var skipped = 0;
    var persisted = true;
    for (int from = 0; from < records.length; from += 4) {
      final batch = records.skip(from).take(4);
      final byUri = {for (final entry in batch) entry.value['uri']: entry.key};
      final results = await files.invokeListMethod<dynamic>('metadata', {
        'tracks': batch.map((e) => e.value).toList(),
      });
      for (final result in results ?? []) {
        final data = Map<String, dynamic>.from(result);
        final id = byUri[data['uri']];
        final t = tracks[id];
        if (id == null ||
            t == null ||
            t.sourceId != sourceId ||
            !t.available ||
            t.uri != data['uri']) {
          continue;
        }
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
    return (persisted: persisted, skipped: skipped);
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
