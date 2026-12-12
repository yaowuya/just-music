import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'model.dart';

/// 系统媒体控件通过此接口操作应用队列，选曲和进度由控制器维护。
abstract interface class PlaybackCommands {
  /// 继续播放当前曲目，必要时从记录的进度重新加载。
  Future<void> resume();

  /// 暂停播放或取消待播请求，保留当前进度。
  Future<void> pause();

  /// 手动切到下一首，单曲循环时也允许跳过当前曲目。
  Future<void> next();

  /// 切到上一首，随机播放时优先回退到之前选中的曲目。
  Future<void> previous();

  /// 按曲内绝对毫秒数定位，时长未知或正在载入时忽略。
  Future<void> seek(int ms);

  /// 设置相对原速的播放倍数，后续曲目沿用该值。
  void setRate(double value);
}

/// Android media session and Flutter both dispatch to the same queue owner.
class Playback extends BaseAudioHandler {
  final audio = AudioPlayer();
  final PlaybackCommands commands;

  /// 监听播放器事件和播放开关，将两类变动都同步到系统媒体会话。
  Playback(this.commands) {
    audio.playbackEventStream.listen((_) => _update(), onError: (Object _) {});
    audio.playingStream.listen((_) => _update());
  }

  /// 初始化 Android 后台播放服务和音乐音频会话，系统操作交给 [commands]。
  static Future<Playback> start(PlaybackCommands commands) async {
    final handler = await AudioService.init<Playback>(
      builder: () => Playback(commands),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.yaowuya.just_music.playback',
        androidNotificationChannelName: '音乐播放',
        androidNotificationIcon: 'drawable/ic_status',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    return handler;
  }

  /// 向系统发布当前曲目信息，时长未知或缺少封面时省略对应值。
  void describe(Track t) {
    mediaItem.add(
      MediaItem(
        id: t.id,
        title: t.title,
        artist: t.credit,
        album: t.album,
        duration: t.durationMs > 0
            ? Duration(milliseconds: t.durationMs)
            : null,
        artUri: t.art.isEmpty ? null : Uri.file(t.art),
      ),
    );
  }

  void _update() {
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          audio.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        processingState: switch (audio.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: audio.playing,
        updatePosition: audio.position,
        bufferedPosition: audio.bufferedPosition,
        speed: audio.speed,
      ),
    );
  }

  @override
  Future<void> play() => commands.resume();
  @override
  Future<void> pause() => commands.pause();
  @override
  Future<void> skipToPrevious() => commands.previous();
  @override
  Future<void> skipToNext() => commands.next();
  @override
  Future<void> seek(Duration position) =>
      commands.seek(position.inMilliseconds);
  @override
  Future<void> fastForward() =>
      seek(audio.position + const Duration(seconds: 15));
  @override
  Future<void> rewind() => seek(audio.position - const Duration(seconds: 15));
  @override
  Future<void> setSpeed(double speed) async => commands.setRate(speed);

  /// 先让控制器保存进度，再停止播放器并结束系统媒体服务。
  @override
  Future<void> stop() async {
    await commands.pause();
    await audio.stop();
    await super.stop();
  }

  /// 从最近任务中划走应用时，正在播放的音频继续在后台运行。
  @override
  Future<void> onTaskRemoved() async {
    if (!audio.playing) await stop();
  }
}
