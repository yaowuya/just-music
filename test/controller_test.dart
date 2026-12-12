import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MusicController c;
  setUp(() {
    c = MusicController();
    c.sources['local'] = Source('local', '本地音乐');
    for (final id in ['a', 'b', 'c']) {
      c.tracks[id] = Track.fromMap({
        'id': id,
        'uri': 'content://test/$id',
        'sourceId': 'local',
        'title': id,
        'durationMs': 100000,
      });
    }
    c.reconcile();
  });
  tearDown(() => c.dispose());
  test('启动链接含无效编码时保留当前外观，仍可响应下一条正常链接', () {
    c.applyLink('zhitingge://open?style=pulse');
    expect(c.green, isTrue);
    c.applyLink('zhitingge://open?style=%FF');
    expect(c.green, isTrue);
    c.applyLink('zhitingge://open?style=record');
    expect(c.green, isFalse);
  });
  test('保留当前歌曲及进度，随机与单曲互斥', () {
    c.position.value = 43582;
    c.shuffleMode();
    expect(c.mode, PlayMode.shuffle);
    c.cycleRepeat();
    expect(c.mode, PlayMode.all);
    c.cycleRepeat();
    expect(c.mode, PlayMode.one);
    c.playNext(c.songs.last);
    expect(c.queue[1].id, 'c');
    c.keepCurrent();
    expect(c.queue.single.id, 'a');
    expect(c.position.value, 43582);
    c.setGreen(true);
    c.setDisplay('dark');
    expect(c.position.value, 43582);
    expect(c.recent, isEmpty);
  });
  testWidgets('睡眠定时可以取消和重新启动，旧定时器不会干扰', (tester) async {
    c.setSleep(15);
    await tester.pump(const Duration(minutes: 10));
    c.setSleep(null);
    expect(c.sleepUntil, isNull);
    c.setSleep(30);
    await tester.pump(const Duration(minutes: 5));
    expect(c.sleepUntil, isNotNull);
    await tester.pump(const Duration(minutes: 25));
    expect(c.sleepUntil, isNull);
  });
  test('关闭当前音源不会留下错误进度或失效队列项', () async {
    c.position.value = 20305;
    final stopping = c.toggleSource(c.sources['local']!);
    expect(c.current, isNull, reason: '等待平台 stop 时，系统播放键必须无法重新启动停用曲目');
    await stopping;
    expect(c.current, isNull);
    expect(c.queue, isEmpty);
    expect(c.position.value, 0);
    await c.toggleSource(c.sources['local']!);
    expect(c.queue.length, 3);
    expect(c.playing, isFalse);
  });
}
