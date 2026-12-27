import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/main.dart';
import 'package:just_music/browse.dart';
import 'package:just_music/sources.dart';
import 'package:just_music/controller.dart';
import 'package:just_music/model.dart';
import 'package:just_music/widgets.dart';

void main() {
  testWidgets('首页不预构建其他标签页，返回音乐库保留分类', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTab, skipOffstage: false), findsNothing);
    expect(find.byType(SourcesTab, skipOffstage: false), findsNothing);
    await tester.tap(find.text('音乐库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐库'));
    await tester.pumpAndSettle();
    expect(find.text('1 个歌单'), findsOneWidget);
  });

  testWidgets('离屏时音源停用，返回音乐库不能显示旧曲目', (tester) async {
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    c.tracks['t'] = Track.fromMap({
      'id': 't',
      'title': 'Free Fall',
      'sourceId': 'local',
      'uri': 'file:///a',
    });
    c.reconcile();
    c.setTab(1);
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.byType(SongRow), findsOneWidget);
    await tester.tap(find.text('音源').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐库'));
    await tester.pumpAndSettle();
    expect(find.byType(SongRow), findsNothing);
    expect(find.text('音乐库还没有歌曲'), findsOneWidget);
    expect(find.text('Free Fall'), findsNothing);
  });

  testWidgets('从指定歌单搜歌，点加号直接加入且不改变队列和位置', (tester) async {
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    for (final name in ['Song A', 'Song B']) {
      c.tracks[name] = Track.fromMap({
        'id': name,
        'title': name,
        'sourceId': 'local',
        'uri': 'file:///$name',
      });
    }
    c.reconcile();
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    c.saveList('Night');
    c.setTab(1);
    c.position.value = 12345;
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加歌曲'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('加入 Night'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'song b');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('加入 Night'));
    await tester.pumpAndSettle();
    expect(c.playlists['Night'], ['Song B']);
    expect(find.text('匹配的歌曲已在歌单中'), findsOneWidget);
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('加入 Night'));
    await tester.pumpAndSettle();
    expect(find.text('所有歌曲都已加入'), findsOneWidget);
    expect(c.playlists['Night'], ['Song B', 'Song A']);
    expect(c.favorites, isEmpty);
    expect(c.current?.id, 'Song A');
    expect(c.position.value, 12345);
    expect(c.playing, isFalse);
    expect(c.order.ids, ['Song A', 'Song B']);
  });

  testWidgets('加歌反馈不遮挡末行，连续添加无需等待', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    for (var n = 0; n < 24; n++) {
      c.tracks['$n'] = Track.fromMap({
        'id': '$n',
        'title': 'Song $n',
        'sourceId': 'local',
        'uri': 'file:///$n',
      });
    }
    c.reconcile();
    c.saveList('Night');
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加歌曲'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SongRow).first, const Offset(0, -1800));
    await tester.pumpAndSettle();
    Finder button(int n) => find.descendant(
      of: find.ancestor(
        of: find.text('Song $n'),
        matching: find.byType(SongRow),
      ),
      matching: find.byTooltip('加入 Night'),
    );
    await tester.tap(button(22));
    await tester.pumpAndSettle();
    expect(button(23).hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('已加入《Song 22》'), findsOneWidget);
    await tester.tap(button(23));
    await tester.pumpAndSettle();
    expect(c.playlists['Night'], ['22', '23']);
  });

  testWidgets('360×640 有历史记录仍能直接打开歌单，提示不挡底部导航', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    c.tracks['t'] = Track.fromMap({
      'id': 't',
      'title': 'Free Fall',
      'sourceId': 'local',
      'uri': 'file:///a',
    });
    c.reconcile();
    c.recordStart(c.current!);
    c.saveList('Night');
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.text('Night').hitTestable(), findsOneWidget);
    c.notice('扫描完成，新增 0 首');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('音乐库').hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(MiniPlayer)).dy),
    );
  });

  testWidgets('键盘弹起时可搜索并加入喜欢，收起后迷你条仍可用', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    c.tracks['t'] = Track.fromMap({
      'id': 't',
      'title': 'Like me',
      'sourceId': 'local',
      'uri': 'file:///a',
    });
    c.reconcile();
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我喜欢的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加歌曲'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding(bottom: 285);
    await tester.enterText(find.byType(TextField), 'Like');
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer), findsNothing);
    await tester.tap(find.byTooltip('加入 我喜欢的'));
    await tester.pumpAndSettle();
    expect(c.favorites, {'t'});
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放队列').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('短屏大字下，歌曲行与迷你播放器不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final c = MusicController();
    addTearDown(c.dispose);
    c.sources['local'] = Source('local', '本机');
    c.tracks['t'] = Track.fromMap({
      'id': 't',
      'title': '很长的曲目名称',
      'sourceId': 'local',
      'uri': 'file:///a',
    });
    c.reconcile();
    c.setTab(1);
    await tester.pumpWidget(MyApp(controller: c));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(SongRow)).height, greaterThan(61));
    expect(
      tester.getSize(find.byTooltip('喜欢')).height,
      greaterThanOrEqualTo(48),
    );
  });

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
