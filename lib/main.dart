import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'browse.dart';
import 'controller.dart';
import 'sources.dart';
import 'widgets.dart';

/// 限制全局图片缓存条目数，等待曲库和播放服务初始化后再启动界面。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 160;
  final controller = MusicController();
  await controller.initialize();
  runApp(MyApp(controller: controller));
}

/// 按 [night] 选择深浅色，[green] 为真时使用律动绿，否则使用唱片红。
ThemeData themeFor(bool night, bool green) {
  final background = night ? const Color(0xff171517) : const Color(0xfffffdfc);
  final text = night ? const Color(0xfff6f6f7) : const Color(0xff211d1f);
  final highlight = green
      ? (night ? lime : const Color(0xff507900))
      : (night ? const Color(0xffff616a) : const Color(0xffd52b37));
  final sheet = night ? const Color(0xff1b1b1f) : Colors.white;
  final brightness = night ? Brightness.dark : Brightness.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: highlight,
        brightness: brightness,
      ).copyWith(
        surface: background,
        onSurface: text,
        primary: highlight,
        onPrimary: night ? Colors.black : Colors.white,
        surfaceContainer: night
            ? const Color(0xff28272b)
            : const Color(0xfff7f4f4),
        onSurfaceVariant: night
            ? const Color(0xffaca6a7)
            : const Color(0xff757175),
      );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'DM Sans',
    fontFamilyFallback: const ['Noto Sans CJK SC', 'sans-serif'],
    scaffoldBackgroundColor: background,
    iconTheme: IconThemeData(color: text),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sheet,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: text,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

/// 统一管理外观和提示消息，离开前台时请求保存曲库与播放进度。
/// 注入的 [controller] 由调用方初始化和释放，组件只释放自己创建的控制器。
class MyApp extends StatefulWidget {
  const MyApp({super.key, this.controller});
  final MusicController? controller;
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final c = widget.controller ?? MusicController();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  late final StreamSubscription<String> messages;
  late final themes = [
    for (final g in [false, true])
      for (final n in [false, true]) themeFor(n, g),
  ];
  (String, bool)? _appearance;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appearance = (c.display, c.green);
    c.addListener(_update);
    messages = c.notices.stream.listen((s) {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(s), duration: const Duration(seconds: 2)),
        );
    });
    if (c.startupWarning != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        c.notice(c.startupWarning!);
      });
    }
  }

  void _update() {
    if (_appearance != (c.display, c.green)) {
      setState(() {
        _appearance = (c.display, c.green);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) c.save();
  }

  /// 接管带 `style` 参数的链接，由控制器解析配色，其余链接交给后续路由处理。
  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    if (!c.applyLink(routeInformation.uri.toString())) return false;
    c.changed();
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_update);
    messages.cancel();
    if (widget.controller == null) c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '只听歌',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: themes[c.green ? 2 : 0],
    darkTheme: themes[c.green ? 3 : 1],
    themeMode: switch (c.display) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    },
    initialRoute: '/',
    home: _Shell(c),
  );
}

class _Shell extends StatefulWidget {
  _Shell(this.c) : super(key: ObjectKey(c));
  final MusicController c;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  // 复用离屏页的 Widget，保留分类、滚动位置，不让播放通知触发隐藏页构建。
  final _pages = List<Widget>.filled(3, const SizedBox.shrink());
  MusicController get c => widget.c;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, child) {
      _pages[c.tab] = switch (c.tab) {
        0 => HomeTab(c),
        1 => LibraryTab(c, key: ValueKey(c.libraryRequest)),
        _ => SourcesTab(c),
      };
      final scheme = Theme.of(context).colorScheme;
      final overlay = dark(context)
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(
          bottomNavigationBar: SafeArea(top: false, child: MusicBar(c)),
          body: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(
                    (c.green ? lime : red).withValues(alpha: .10),
                    scheme.surface,
                  ),
                  scheme.surface,
                ],
                stops: const [0, .36],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: IndexedStack(
                      index: c.tab,
                      children: [
                        for (var i = 0; i < _pages.length; i++)
                          TickerMode(enabled: i == c.tab, child: _pages[i]),
                      ],
                    ),
                  ),
                  if (c.importStatus != null)
                    Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          const SizedBox.square(
                            dimension: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.5),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              c.importStatus!,
                              maxLines: 1,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
