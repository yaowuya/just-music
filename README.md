# just-music · 只听歌

Flutter Android 个人音乐播放器，版本 0.1.0。首次打开是唱片红白天模式，空库等待用户导入。测试录音和设计原型均不随安装包分发。

从 [GitHub Releases](https://github.com/yaowuya/just-music/releases) 下载已签名的通用 APK 和 SHA-256 校验文件。公开版与早期调试验收包的签名不同，无法直接覆盖安装。卸载验收包会清除曲库记录、歌单和应用内离线缓存，不会删除自行导入的原始文件。

## 使用

- 在「音源」或右上角「＋」中选择「扫描手机音乐」。只在手动扫描时请求读取权限，自动跳过铃声、通知音和闹钟。系统未索引的歌曲可通过文件夹导入。
- 点击「导入音乐」选择本地歌曲或音乐文件夹。文件夹扫描包含子目录。封面优先读取可用内嵌图，其次是同名图、目录图和本地生成图。
- 在「音源」中点击来源卡片可以查看曲库、重新同步或重新选择。关闭开关会隐藏该来源曲目并停止对应的播放，保留收藏和歌单关系。
- 「添加网络音源」支持无需认证的 HTTPS 音频直链和普通 M3U 列表。可手动填入授权示例试听，点击歌曲菜单的「下载到本机」可离线收听。离线缓存位于应用私有目录，卸载应用或清除应用数据会删除缓存。原始本地音频不会被改写。
- 点迷你条进入播放器，左右滑动封面切换歌曲，点击封面切换歌词，长按歌词定位。可同目录放置同名 LRC，也可通过歌曲菜单单独选择。拖动进度条时使用本地预览，松手后才定位。
- 首次播放时 Android 可能请求通知权限。系统媒体会话支持暂停、继续和切歌。恢复应用后不会自动开始播放。

## 开发与构建

工程使用 Flutter 3.47.8、Dart 3.13.7 和 Android SDK 36 验证，最低支持 Android 7.0。运行测试前需要可用的 Flutter Android 工具链。如使用本地 HTTP 代理，将 localhost 和 127.0.0.1 加入 NO_PROXY 以便测试进程通信。

```powershell
flutter pub get
```

```powershell
flutter analyze
```

```powershell
flutter test
```

```powershell
flutter build apk --release
```

本地开发可用 `flutter run` 启动调试版。上面的 Release 命令生成未签名的 `build/app/outputs/flutter-apk/app-release.apk`，包含 arm64-v8a、armeabi-v7a 和 x86_64。发布时用 Android SDK Build Tools 的 `apksigner` 在 Gradle 之外签名。后续更新必须沿用同一把发布密钥，并递增 `pubspec.yaml` 中的构建号。

以下示例假设 `apksigner` 位于 PATH 中，`JUST_MUSIC_SIGNING_DIR` 指向仓库外的受保护目录。不要提交或上传密钥及密码文件。

```powershell
apksigner sign --ks "$env:JUST_MUSIC_SIGNING_DIR/just-music.p12" --ks-type PKCS12 --ks-key-alias just-music --ks-pass "file:$env:JUST_MUSIC_SIGNING_DIR/password.txt" --v4-signing-enabled false --out just-music-signed.apk build/app/outputs/flutter-apk/app-release.apk
```

```powershell
apksigner verify --verbose --print-certs just-music-signed.apk
```

## 模块与素材

Flutter 界面和状态由 `lib/` 维护。`controller.dart` 统一调度队列、音频和进度，`playback.dart` 接入 just_audio 与 Android 媒体会话，`store.dart` 将索引与快照保存在 SQLite。Android 文件导入代码位于 `android/app/src/main/kotlin/com/yaowuya/just_music/`，使用系统文件选择器，不请求全盘访问。图标与字体来自设计包，DM Sans 许可位于 [DM-Sans-OFL.txt](assets/fonts/DM-Sans-OFL.txt)。

示例直链指向 [Carefree](https://incompetech.com/music/royalty-free/index.html?isrc=USUAN1400037)，作者 Kevin MacLeod，来自 [incompetech.com](https://incompetech.com/)，授权为 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。只有用户主动添加后才访问该地址。
