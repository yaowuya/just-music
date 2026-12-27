import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:just_music/main.dart';

void main() {
  testWidgets('首页使用原色应用标志，不能被单色图标滤镜覆盖', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    final logos = tester.widgetList<SvgPicture>(find.byType(SvgPicture)).where((
      picture,
    ) {
      final loader = picture.bytesLoader;
      return loader is SvgAssetLoader &&
          loader.assetName == 'assets/icons/app_logo.svg';
    });
    expect(logos, hasLength(1));
    expect(logos.single.colorFilter, isNull);
  });

  testWidgets('首次启动可直接扫描手机音乐，不需要先打开添加面板', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    expect(find.text('扫描手机音乐').hitTestable(), findsOneWidget);
    expect(find.text('添加网络音源').hitTestable(), findsOneWidget);
  });

  testWidgets('首次启动为白天，三入口，空库可直接导入', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    for (final text in ['只听歌', '首页', '音乐库', '音源', '导入音乐', '添加网络音源']) {
      expect(find.text(text), findsWidgets);
    }
    expect(find.byTooltip('播放队列'), findsNothing);
    expect(
      Theme.of(tester.element(find.text('首页'))).brightness,
      Brightness.light,
    );
    await tester.tap(find.text('音乐库'));
    await tester.pumpAndSettle();
    expect(find.text('单曲'), findsOneWidget);
    await tester.tap(find.text('音源').last);
    await tester.pumpAndSettle();
    expect(find.text('本地音乐'), findsWidgets);
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加网络音源'));
    await tester.pumpAndSettle();
    expect(find.text('添加到音乐库'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
    await tester.tap(find.text('音源'));
    await tester.pumpAndSettle();
    expect(find.text('本地音乐'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
