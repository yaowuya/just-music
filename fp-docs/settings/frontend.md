# FeaturePilot Frontend Settings

## Frontend Framework and Source Locations

- Framework: Flutter Android 移动客户端，不是 Web 应用。
- Source roots: `lib/`、`test/` 和 `android/app/src/main/`。
- Route locations: `lib/main.dart` 组织首页、音乐库和音源，`lib/browse_detail.dart` 与 `lib/sheets.dart` 打开详情、搜索和播放器。

## Code Standards

- Built-in preset: none
- Rule resources: N/A
- Applies to: appRoot `.`，Flutter 3.47.8 / Dart 3.13.7 验证环境。依赖声明见 `pubspec.yaml`，入口为 `lib/main.dart`，Android 构建入口为 `android/app/build.gradle.kts`。
- Project rule sources: `analysis_options.yaml`，通过 `package:flutter_lints/flutter.yaml` 检查 Dart 源码和测试；按配置排除 `android/**` 和 `build/**`。Android 原生代码由平台构建另行验证。
- Confirmed overrides: none

## Component Library and Imports

- Library: Flutter Material、`flutter_svg` 和 `lib/widgets.dart` 中的共享组件。
- Import patterns: 依赖用 `package:` 路径，同目录模块用相对路径。
- Component prefix: 无统一前缀。

## Design Tokens and Styling

- Token/style sources: `lib/main.dart` 的主题、`lib/widgets.dart` 的共享样式和 `assets/` 的 SVG 与字体。
- Layout/responsive rules: 适配系统安全区域，短屏允许滚动。完整播放器和迷你条共用播放状态。

## Figma / Screenshot Handling

- Design sources: 只听歌「唱片红」移动端设计包 1.1，设计原稿留在本地。
- Mapping rules: 按逻辑像素和交互状态对照设计稿，不复刻模拟状态栏。

## Prototype Base Reference

- Selected app and root: `just_music`，`.`。
- Base manifest: not initialized
- Source/build/preview rules: 直接验证 Android 应用，无独立 Web 原型。

## Preview and Visual Verification

- Local preview command: `flutter run`，选择 Android 设备。
- Browser/visual checks: 运行 `flutter analyze` 和 `flutter test`，在 Android 上检查文件授权、播放、后台切歌和重启恢复。

## Unknowns

实体手机上的来电和蓝牙中断行为仍需实测。
