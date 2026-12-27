import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'model.dart';
import 'network_source.dart';
import 'playback.dart';
import 'store.dart';

part 'imports.dart';

/// 调用 Android 文件选择、目录扫描、标签读取和通知授权功能。
const files = MethodChannel('just_music/files');

/// 统一调度界面和系统媒体控件的播放请求，维护曲库、播放进度和会话存储。
class MusicController extends Library implements PlaybackCommands {
  CatalogStore? _store;
  Playback? _service;
  AudioPlayer? get _player => _service?.audio;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final position = ValueNotifier(0);
  final notices = StreamController<String>.broadcast();
  final downloading = <String>{};
  final downloadProgress = ValueNotifier<Map<String, String>>({});

  /// 返回指定曲目的下载进度，收到首个进度回调前显示连接提示。
  String downloadLabel(String id) => downloadProgress.value[id] ?? '正在连接';
  String? error, importStatus, startupWarning;
  int tab = 0, _request = 0;
  int get durationMs => current?.durationMs ?? 0;
  String? _active;
  bool playing = false,
      loading = false,
      _waiting = false,
      _advancing = false,
      _notified = false;
  Timer? _sleep, _saveTimer, _periodic;
  DateTime? sleepUntil;

  /// 应用启动时调用一次，恢复上次进度并订阅播放事件，保持暂停。初始化异常写入 [startupWarning]。
  Future<void> initialize() async {
    try {
      _store = await CatalogStore.open(this);
      position.value = durationMs > 0
          ? restoredMs.clamp(0, durationMs)
          : max(0, restoredMs);
    } catch (e) {
      startupWarning = '无法打开曲库，本次更改可能无法保存';
      debugPrint('曲库初始化失败 $e');
    }
    applyLink(WidgetsBinding.instance.platformDispatcher.defaultRouteName);
    try {
      _service = await Playback.start(this);
      final audio = _player!;
      _subscriptions.addAll([
        audio.positionStream.listen((value) {
          if (_waiting || _active == null || _active != current?.id) return;
          position.value = max(0, value.inMilliseconds);
        }),
        audio.playerStateStream.listen(_onState),
        audio.durationStream.listen((value) {
          if (!_waiting &&
              _active != null &&
              current?.id == _active &&
              value != null &&
              value.inMilliseconds > 0 &&
              value.inMilliseconds != durationMs) {
            current!.durationMs = value.inMilliseconds;
            _service!.describe(current!);
            save([current!]);
            notifyListeners();
          }
        }),
        audio.errorStream.listen((_) {
          if (!_waiting && _active != null) _fail(_request);
        }),
      ]);
      _periodic = Timer.periodic(const Duration(seconds: 5), (_) async {
        final id = _active;
        if (!playing || _waiting || id == null || id != current?.id) return;
        try {
          await _store?.writeProgress(position.value);
        } catch (e) {
          _saveFailed(e);
        }
      });
    } catch (e) {
      startupWarning = '音频服务启动失败，请重新启动应用';
      debugPrint('播放初始化失败 $e');
    }
  }

  /// 有效的风格参数返回 true，交由调用方刷新界面；格式错误的链接不影响启动。
  bool applyLink(String link) {
    try {
      // Dart 在读取查询参数时才解码 UTF-8，tryParse 成功不代表参数有效。
      final style = Uri.tryParse(link)?.queryParameters['style'];
      if (style != 'pulse' && style != 'record') return false;
      green = style == 'pulse';
      return true;
    } on FormatException {
      return false;
    }
  }

  /// 外部入口每次都应回到单曲页，即使指定的音源与上次相同。页内筛选则不切换分类。
  int libraryRequest = 0;

  /// 从音源页、导入结果和播放器打开指定来源的单曲列表。
  void browseSource(String? sourceId) {
    libraryRequest++;
    tab = 1;
    setFilter(sourceId);
  }

  /// 切换当前主页面，选中的页签仅在本次运行中有效。
  void setTab(int index) {
    tab = index;
    notifyListeners();
  }

  /// 立即通知监听者，将连续变更合并为一次延迟的会话写入。曲目变更需另行传给 [save]。
  @override
  void changed() {
    notifyListeners();
    if (_store == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 120), save);
  }

  /// 仅在会话和 [edits] 都写入成功后返回 true。写入失败时内存中的内容仍可使用。
  Future<bool> save([Iterable<Track> edits = const []]) async {
    final store = _store;
    if (store == null) {
      if (edits.isNotEmpty) notice('曲库不可用，更改尚未保存');
      return false;
    }
    try {
      await store.write(position.value, edits);
      return true;
    } catch (e) {
      _saveFailed(e);
      return false;
    }
  }

  void _saveFailed(Object error) {
    debugPrint('保存曲库失败 $error');
    notice('保存失败，请检查设备存储空间');
  }

  /// 向当前订阅者广播一次提示，提示流关闭后忽略。
  void notice(String message) {
    if (!notices.isClosed) notices.add(message);
  }

  /// 切歌期间旧音频仍可能发送事件，只有已载入且与当前选曲一致的状态才能更新界面。
  void _onState(PlayerState state) {
    if (_waiting || _active == null || _active != current?.id) return;
    if (state.processingState == ProcessingState.completed && !_advancing) {
      _finish();
      return;
    }
    loading =
        state.processingState == ProcessingState.buffering ||
        state.processingState == ProcessingState.loading;
    playing = state.playing && state.processingState == ProcessingState.ready;
    if (playing) {
      recordStart(current!);
    } else if (!loading) {
      save();
    }
    notifyListeners();
  }

  /// 处理自然结束，避免切歌期间重复推进队列。顺序播放到末尾时暂停并归零。
  Future<void> _finish() async {
    _advancing = true;
    final request = _request;
    try {
      final nextId = order.advance(natural: true);
      if (nextId != null) {
        await _start();
      } else {
        await pause();
        if (request == _request) await seek(0);
      }
    } finally {
      _advancing = false;
    }
  }

  void _fail(int request) {
    if (request != _request || current == null) return;
    _active = null;
    _waiting = false;
    playing = false;
    loading = false;
    _player?.pause();
    final s = sources[current!.sourceId];
    final remote = s?.remote == true && current!.local.isEmpty;
    error = remote ? '网络音源不可用，请检查网络或链接' : '无法播放这首歌，请检查文件或重新授权';
    if (s != null) s.problem = remote ? '网络不可用，点击重试' : '文件不可用，点击重新选择';
    changed();
  }

  /// 从指定毫秒位置加载当前曲目。切歌或取消会使请求编号失效，阻止旧请求在等待后抢回播放权。
  Future<void> _start({int ms = 0}) async {
    final track = current;
    if (track == null) return;
    final request = ++_request;
    playing = false;
    loading = true;
    _waiting = true;
    _active = null;
    error = null;
    position.value = ms;
    changed();
    final audio = _player;
    if (audio == null) {
      _fail(request);
      return;
    }
    try {
      await audio.pause();
      if (request != _request) return;
      if (!_notified) {
        _notified = true;
        unawaited(
          files.invokeMethod<void>('notifications').catchError((Object _) {}),
        );
      }
      if (track.local.isNotEmpty && !await File(track.local).exists()) {
        track.local = '';
        save([track]);
      }
      if (request != _request) return;
      _service!.describe(track);
      final value = await audio
          .setUrl(
            track.location,
            initialPosition: Duration(milliseconds: ms),
            tag: track.id,
          )
          .timeout(const Duration(seconds: 25));
      if (request != _request) return;
      if (value != null && value.inMilliseconds > 0) {
        track.durationMs = value.inMilliseconds;
      }
      await audio.setSpeed(speed);
      final selected = current;
      if (request != _request ||
          selected == null ||
          selected.id != track.id ||
          !enabled(selected)) {
        return;
      }
      _waiting = false;
      _active = selected.id;
      loading = false;
      sources[selected.sourceId]?.problem = '';
      if (track.durationMs > 0) selected.durationMs = track.durationMs;
      _service!.describe(selected);
      save([selected]);
      _playAudio(request);
    } catch (_) {
      _fail(request);
    }
  }

  void _playAudio(int request) {
    final audio = _player!;
    unawaited(
      audio.play().catchError((Object _) {
        _fail(request);
      }),
    );
    _onState(audio.playerState);
  }

  /// 起始曲目可用时，用列表中的可用曲目替换队列并播放。列表缺少起始曲目时从首项开始。
  Future<void> playList(List<Track> list, Track start) async {
    if (!enabled(start)) return;
    order.replace(list.where(enabled).map((e) => e.id), start.id);
    if (current != null) await _start();
  }

  /// 一次性打乱可用曲目并按顺序播放，列表为空时保持原队列。
  Future<void> randomList(List<Track> list) async {
    final available = list.where(enabled).toList()..shuffle();
    if (available.isEmpty) return;
    order.mode = PlayMode.sequence;
    await playList(available, available.first);
  }

  /// 从头播放队列中的指定曲目，忽略队外曲目。
  Future<void> playAt(Track t) async {
    if (order.choose(t.id) != null) await _start();
  }

  @override
  Future<void> resume() async {
    if (current == null || playing) return;
    if (_active != current!.id ||
        _player?.processingState == ProcessingState.idle) {
      await retry();
    } else {
      _playAudio(_request);
    }
  }

  /// 播放或加载中时暂停，其余状态尝试从当前进度继续。
  Future<void> toggle() => playing || loading ? pause() : resume();

  /// 从记录的进度重新加载当前曲目，离线文件缺失时回退到原始地址。
  Future<void> retry() => _start(ms: position.value);
  @override
  Future<void> pause() async {
    if (_waiting) {
      _request++;
      _waiting = false;
      _active = null;
    }
    playing = false;
    loading = false;
    notifyListeners();
    await _player?.pause();
    await save();
  }

  @override
  Future<void> next() async {
    if (order.advance() != null) await _start();
  }

  @override
  Future<void> previous() async {
    if (order.back() != null) await _start();
  }

  @override
  Future<void> seek(int ms) async {
    if (durationMs <= 0 || _waiting) return;
    final target = ms.clamp(0, durationMs);
    position.value = target;
    final request = _request;
    try {
      if (_active != null) await _player?.seek(Duration(milliseconds: target));
      if (request == _request) await save();
    } catch (_) {
      if (request == _request) notice('定位失败，请重试');
    }
  }

  /// 指定优先播放的下一首并通知界面，保持当前播放进度。
  void playNext(Track track) {
    order.insertNext(track.id);
    changed();
  }

  /// 清除当前曲目以外的队列项，不中断播放。
  void keepCurrent() {
    order.keepCurrent();
    changed();
  }

  /// 移除当前项时优先选中其后继，末项则选中前一首。仅在移除前正在播放时续播。
  Future<void> removeQueued(Track t) async {
    final wasCurrent = t.id == order.current;
    final at = order.ids.indexOf(t.id);
    final continuePlaying = playing;
    order.retain((id) => id != t.id);
    if (wasCurrent) {
      if (order.ids.isNotEmpty) {
        order.current = order.ids[at.clamp(0, order.ids.length - 1)];
      }
      await _resetPlayback();
      if (continuePlaying && current != null) await _start();
    }
    changed();
  }

  Future<void> _resetPlayback() async {
    _request++;
    _active = null;
    _waiting = false;
    playing = false;
    loading = false;
    error = null;
    position.value = 0;
    await _player?.stop();
    if (current != null) _service?.describe(current!);
    changed();
  }

  /// 切换音源并保存会话。停用当前音源时先清理队列再等待播放器停止，防止系统控件重播已停用曲目。
  Future<void> toggleSource(Source source) async {
    final stopCurrent = source.enabled && current?.sourceId == source.id;
    source.enabled = !source.enabled;
    reconcile();
    if (stopCurrent) {
      await _resetPlayback();
    } else {
      changed();
    }
    await save();
  }

  /// 开启随机模式会退出循环，关闭随机模式时回到顺序播放。
  void shuffleMode() {
    order.mode = mode == PlayMode.shuffle
        ? PlayMode.sequence
        : PlayMode.shuffle;
    changed();
  }

  /// 在列表循环、单曲循环和顺序播放之间轮换，从随机模式切入时先启用列表循环。
  void cycleRepeat() {
    order.mode = switch (mode) {
      PlayMode.one => PlayMode.sequence,
      PlayMode.all => PlayMode.one,
      _ => PlayMode.all,
    };
    changed();
  }

  @override
  void setRate(double value) {
    speed = value;
    _player?.setSpeed(value);
    changed();
  }

  /// 按分钟重设定时暂停，传入 null 取消已有定时器。
  void setSleep(int? minutes) {
    _sleep?.cancel();
    sleepUntil = null;
    if (minutes != null) {
      final span = Duration(minutes: minutes);
      sleepUntil = DateTime.now().add(span);
      _sleep = Timer(span, () {
        sleepUntil = null;
        pause();
      });
    }
    notifyListeners();
  }

  /// 跨源切换时仅在匹配唯一时接续当前进度，匹配失败则打开目标曲库。
  /// 无当前曲目或目标音源已停用时直接返回 false。返回 true 表示已选中目标音源，播放仍可能失败。
  Future<bool> switchTo(Source source) async {
    final old = current;
    if (old == null || !source.enabled) return false;
    if (source.id == old.sourceId) return true;
    final candidates = songs.where(
      (t) => t.sourceId == source.id && t.matches(old),
    );
    if (candidates.length != 1) {
      browseSource(source.id);
      return false;
    }
    final candidate = candidates.single;
    final at = position.value;
    final run = playing;
    final newOrder = order.ids
        .where((id) => id != candidate.id)
        .map((id) => id == old.id ? candidate.id : id)
        .toList();
    order.replace(newOrder, candidate.id);
    if (run) {
      await _start(ms: at);
    } else {
      await _resetPlayback();
      position.value = at;
      changed();
    }
    return true;
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _periodic?.cancel();
    _saveTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    position.dispose();
    downloadProgress.dispose();
    notices.close();
    _player?.dispose();
    super.dispose();
  }
}
