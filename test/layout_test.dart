import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/main.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/model.dart';
import 'package:just_music/widgets.dart';

void main() {
  testWidgets('从音源重新查看同一曲库时回到单曲，而非停留在全部歌单', (tester) async {
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本地示例');
    c.tracks['a'] = Track.fromMap({
      'id': 'a',
      'sourceId': 'local',
      'title': '样本',
      'uri': 'content://music/a',
    });
    c.reconcile();
    c.setFilter('local');
    c.setTab(1);
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    expect(find.text('1 个歌单'), findsOneWidget);
    await tester.tap(find.text('音源').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地示例'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看曲库').last);
    await tester.pumpAndSettle();
    expect(c.filter, 'local');
    expect(find.byType(SongRow), findsOneWidget);
  });
  for (final size in [
    const Size(360, 640),
    const Size(360, 765),
    const Size(375, 667),
    const Size(390, 844),
  ]) {
    testWidgets('M02 M15 M24 ${size.width}×${size.height} 有曲库时检查布局、外观与队列', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = MusicController();
      addTearDown(c.dispose);
      c.sources['local'] = Source('local', '我的本地音乐文件夹');
      for (int i = 0; i < 8; i++) {
        final t = Track.fromMap({
          'uri': 'content://music/$i',
          'title': '春日来信 $i ${'Long name ' * 5}',
          'artist': '测试艺人',
          'durationMs': 90000,
          'sourceId': 'local',
          'folder': '测试目录',
        });
        c.tracks[t.id] = t;
        c.recordStart(t);
      }
      c.reconcile();
      c.position.value = 35600;
      await tester.pumpWidget(MyApp(controller: c));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('外观模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('夜间模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('律动绿'));
      await tester.pumpAndSettle();
      expect(c.position.value, 35600);
      expect(c.green, true);
      expect(c.display, 'dark');
      await tester.tap(find.text('唱片红'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('音乐库').last);
      await tester.pumpAndSettle();
      expect(find.byType(SongRow), findsWidgets);
      await tester.tap(find.byTooltip('喜欢').first);
      await tester.pump();
      expect(c.favorites.length, 1);
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      await tester.enterText(find.byType(TextField), '春日');
      await tester.pumpAndSettle();
      expect(find.text('找到 8 首歌曲'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      expect(find.text('播放队列 · 8'), findsOneWidget);
      await tester.tap(find.text('仅留当前'));
      await tester.pumpAndSettle();
      expect(find.text('播放队列 · 1'), findsOneWidget);
      expect(c.position.value, 35600);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MiniPlayer));
      await tester.pumpAndSettle();
      expect(find.text('正在播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('音源').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.byType(Vinyl), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
