import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/lyrics.dart';
import 'package:just_music/model.dart';
import 'package:just_music/player.dart';
import 'package:just_music/widgets.dart' show Artwork, Vinyl;

// 只保留 M31 及前后定位用的时间点，检出仓库后无需额外下载设计包。
const _sample = '''
[00:48.00]街灯次第亮起
[01:00.00]我们沿着江边慢慢走
[01:11.00]把橘色的日落装进口袋
[01:22.00]下一句
''';

MusicController _controller(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
  addTearDown(tester.view.reset);
  final c = MusicController();
  addTearDown(c.dispose);
  c.sources['local'] = Source('local', '本地音乐');
  c.tracks['track'] = Track.fromMap({
    'id': 'track',
    'sourceId': 'local',
    'uri': 'content://test/track',
    'title': '很长很长的歌名会折行吗很长很长的歌名会折行吗',
    'artist': '艺人',
    'codec': 'MP3',
    'durationMs': 159000,
  });
  c.reconcile();
  c.position.value = 61000;
  return c;
}

void main() {
  test('M31 橘色日落在 01:01 高亮已到达的最近一行', () {
    final lines = parseLyrics(_sample);
    final index = lyricIndexAt(lines, 61000);
    expect(lines[index], (timeMs: 60000, text: '我们沿着江边慢慢走'));
  });

  test('多时间戳展开后按毫秒排序，拖回上一句也能准确定位', () {
    final lines = parseLyrics(
      '[ti:歌名]\r\n[01:07.005][00:02:34]  副歌  \r\n'
      '[00:15.5]过渡\r\n[00:30]间奏',
    );
    expect(lines, [
      (timeMs: 2340, text: '副歌'),
      (timeMs: 15500, text: '过渡'),
      (timeMs: 30000, text: '间奏'),
      (timeMs: 67005, text: '副歌'),
    ]);
    expect(lyricIndexAt(lines, 80000), 3);
    expect(lyricIndexAt(lines, 15500), 1);
    expect(lyricIndexAt(lines, 15499), 0);
    expect(lyricIndexAt(lines, 2339), -1);
  });

  test('空行、无效时间和元数据不会变成可定位的歌词', () {
    final lines = parseLyrics(
      '[ar:歌手]\n[00:08.74]  \n[00:15][00:27]\n[00:61]损坏\n未计时',
    );
    expect(lines, isEmpty);
    expect(lyricIndexAt(lines, 20000), -1);
  });

  testWidgets('拖动时预览时间，松手后同步歌词，时长未知时禁止定位', (tester) async {
    final c = _controller(tester, const Size(360, 640));
    c.current!.lyrics = _sample;
    await tester.pumpWidget(MaterialApp(home: PlayerPage(c)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Vinyl));
    await tester.pumpAndSettle();
    final slider = tester.getRect(find.byType(Slider));
    var seeks = 0;
    c.position.addListener(() => seeks++);
    final touch = await tester.startGesture(
      slider.centerLeft + const Offset(10, 0),
    );
    await touch.moveTo(slider.centerLeft + Offset(slider.width / 4, 0));
    await tester.pump();
    await touch.moveTo(slider.center);
    await tester.pump();
    expect(seeks, 0);
    expect(find.text('1:19'), findsOneWidget);
    await touch.up();
    await tester.pumpAndSettle();
    expect(seeks, 1);
    expect(c.position.value, closeTo(79500, 1));
    expect(
      tester.widget<Text>(find.text('把橘色的日落装进口袋')).style!.fontWeight,
      FontWeight.bold,
    );
    c.current!.durationMs = 0;
    c.changed();
    await tester.pumpAndSettle();
    expect(find.text('--:--'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    await tester.tapAt(slider.centerLeft + const Offset(10, 0));
    await tester.longPress(find.text('我们沿着江边慢慢走'));
    await tester.pumpAndSettle();
    expect(seeks, 1);
    expect(find.text('我们沿着江边慢慢走'), findsOneWidget);
  });

  testWidgets('M21/M23 减少动态效果时仍可从歌词切换外观、倍速和定时', (tester) async {
    final c = _controller(tester, const Size(360, 640));
    c.playing = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: PlayerPage(c),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Vinyl>(find.byType(Vinyl)).spinning, isFalse);
    expect(find.byTooltip('暂停'), findsOneWidget);
    c.current!.lyrics = _sample;
    c.changed();
    await tester.pumpAndSettle();
    expect(find.text('我们沿着江边慢慢走'), findsOneWidget);
    await tester.tap(find.byTooltip('播放设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.25×'));
    await tester.pumpAndSettle();
    expect(c.speed, 1.25);
    await tester.tap(find.text('睡眠定时'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 分钟'));
    await tester.pumpAndSettle();
    expect(c.sleepUntil, isNotNull);
    await tester.tap(find.byTooltip('睡眠定时'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭定时'));
    await tester.pumpAndSettle();
    expect(c.sleepUntil, isNull);
    c.setGreen(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('我们沿着江边慢慢走'));
    await tester.pumpAndSettle();
    expect(find.byType(Vinyl), findsNothing);
    expect(c.playing, isTrue);
    expect(c.position.value, 61000);
  });

  testWidgets('M29 暂停和查看歌词都保留唱片角度，继续播放时按 26 秒一圈旋转', (tester) async {
    final c = _controller(tester, const Size(390, 844));
    c.current!.lyrics = _sample;
    await tester.pumpWidget(MaterialApp(home: PlayerPage(c)));
    await tester.pumpAndSettle();
    final label = find.descendant(
      of: find.byType(Vinyl),
      matching: find.byType(Artwork),
    );
    double angle() =>
        (tester.getTopRight(label) - tester.getTopLeft(label)).direction;
    Future<void> playFor(int seconds) async {
      c.playing = true;
      c.changed();
      await tester.pump();
      await tester.pump();
      await tester.pump(Duration(seconds: seconds));
    }

    await playFor(5);
    expect(angle(), closeTo(5 * math.pi / 13, .01));
    final paused = angle();
    c.playing = false;
    c.changed();
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Vinyl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我们沿着江边慢慢走'));
    await tester.pumpAndSettle();
    expect(angle(), closeTo(paused, .01));
    await playFor(1);
    expect(angle(), closeTo(paused + math.pi / 13, .01));
  });

  testWidgets('歌词区严格按水平距离和方向切歌，顶部下滑超过 54 才收起', (tester) async {
    final c = _controller(tester, const Size(390, 844));
    c.current!.lyrics = _sample;
    c.tracks['other'] = Track.fromMap({
      'id': 'other',
      'sourceId': 'local',
      'uri': 'content://test/other',
      'title': '下一曲',
      'lyrics': _sample,
      'durationMs': 159000,
    });
    c.order.replace(['track', 'other'], 'track');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Navigator.of(
      tester.element(find.byType(Scaffold)),
    ).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(c)));
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(Vinyl));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    await tester.dragFrom(center, const Offset(-55, 0));
    await tester.pumpAndSettle();
    expect(c.current!.id, 'track');
    await tester.dragFrom(center, const Offset(-68, 50));
    await tester.pumpAndSettle();
    expect(c.current!.id, 'track');
    await tester.dragFrom(center, const Offset(-72, 50));
    await tester.pumpAndSettle();
    expect(c.current!.id, 'other');
    await tester.dragFrom(center, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(c.current!.id, 'track');
    await tester.drag(find.text('正在播放'), const Offset(0, 54));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerPage), findsOneWidget);
    await tester.drag(find.text('正在播放'), const Offset(0, 55));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerPage), findsNothing);
  });

  testWidgets('当前曲目清空后安全退出歌词页，不误关上层面板', (tester) async {
    final c = _controller(tester, const Size(375, 667));
    c.current!.lyrics = _sample;
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Navigator.of(
      tester.element(find.byType(Scaffold)),
    ).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(c)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Vinyl));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('睡眠定时'));
    await tester.pumpAndSettle();
    c.order.replace([], null);
    c.changed();
    await tester.pumpAndSettle();
    expect(find.text('15 分钟'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  for (final size in const [Size(360, 640), Size(375, 667), Size(390, 844)]) {
    testWidgets('M20/M24 在 ${size.width.toInt()} 宽度居中显示当前歌词，长按定位，轻点返回', (
      tester,
    ) async {
      final c = _controller(tester, size);
      await tester.pumpWidget(MaterialApp(home: PlayerPage(c)));
      await tester.pumpAndSettle();
      final center = tester.getCenter(find.byType(Vinyl));
      final timeline = tester.getCenter(find.byType(Slider));
      expect(find.byTooltip('播放队列').hitTestable(), findsOneWidget);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(find.text('导入歌词'), findsOneWidget);
      c.current!.lyrics = _sample;
      c.changed();
      await tester.pumpAndSettle();
      final line = find.text('我们沿着江边慢慢走');
      expect(tester.widget<Text>(line).style!.fontWeight, FontWeight.bold);
      expect(tester.getCenter(line).dy, closeTo(center.dy, 1));
      expect(tester.getCenter(find.byType(Slider)), timeline);
      await tester.longPress(find.text('街灯次第亮起'));
      await tester.pumpAndSettle();
      expect(c.position.value, 48000);
      expect(tester.getCenter(find.text('街灯次第亮起')).dy, closeTo(center.dy, 1));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(find.byType(Vinyl), findsOneWidget);
      expect(c.position.value, 48000);
    });
  }
}
