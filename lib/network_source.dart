import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

// Only messages created here may cross the network boundary. SDK exceptions
// can include the complete request URI (including signed query parameters).
class _SourceError extends FormatException {
  const _SourceError(super.message);
}

const _timeout = Duration(seconds: 12);
const _invalidAudio = _SourceError('未检测到有效音频，请检查音乐直链。');

const _downloadLimit = 512 * 1024 * 1024;
const _fileTooLarge = _SourceError('音频文件过大，暂不支持下载超过 512 MiB 的音乐。');
const _playlistLimit = 2 * 1024 * 1024;
const _playlistTooLarge = _SourceError('播放列表过大，最多支持 2 MiB 和 5000 首音乐。');
const _invalidLink = _SourceError('请输入有效的 HTTPS 音乐链接，暂不支持账号认证和本地路径。');
const _audioExtensions = {
  'MP3',
  'M4A',
  'MP4',
  'AAC',
  'FLAC',
  'OGG',
  'OGA',
  'OPUS',
  'WAV',
  'WEBM',
  'AMR',
};
final _invalidCharacters = RegExp(r'[\x00-\x1f\x7f<>\\]');
final _localPath = RegExp(
  r'^/(?:storage|sdcard|mnt|data/user|Users|home|Volumes)/',
  caseSensitive: false,
);

bool _isHttps(Uri uri) {
  return uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      !uri.host.contains('%') &&
      uri.userInfo.isEmpty &&
      uri.port > 0 &&
      uri.port <= 65535;
}

Uri? _resolve(String input, [Uri? base]) {
  if (input.isEmpty ||
      input.length > 16384 ||
      _invalidCharacters.hasMatch(input)) {
    return null;
  }
  final reference = Uri.tryParse(input);
  if (reference == null) return null;
  final uri = base?.resolveUri(reference) ?? reference;
  if (!_isHttps(uri)) return null;
  try {
    // Uri decodes path components lazily, and may reject invalid UTF-8 here.
    uri.pathSegments;
  } on FormatException {
    return null;
  }
  return uri;
}

String _extension(Uri uri) {
  final name = uri.pathSegments.lastOrNull ?? '';
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toUpperCase();
}

/// 以歌单的 HTTPS 地址 [base] 解析相对链接，跳过不可用项，不逐首联网探测。
/// 遇到无效基址、HLS、超过 2 MiB 或 5000 首、无可用曲目时抛出 [FormatException]。
List<Map<String, dynamic>> parseM3u(String text, Uri base) {
  if (!_isHttps(base)) throw _invalidLink;
  if (text.length > _playlistLimit ||
      utf8.encode(text).length > _playlistLimit) {
    throw _playlistTooLarge;
  }
  final tracks = <Map<String, dynamic>>[];
  var title = '';
  var artist = '';
  var durationMs = 0;
  for (final raw in LineSplitter.split(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final tag = line.startsWith('#') ? line.toUpperCase() : '';
    if (tag.startsWith('#EXT-X-')) {
      throw const _SourceError('暂不支持 HLS 播放列表，请使用普通 M3U 歌单。');
    }
    if (tag.startsWith('#EXTINF:')) {
      final comma = line.indexOf(',');
      final seconds = comma > 8
          ? double.tryParse(line.substring(8, comma).trim().split(' ').first)
          : null;
      durationMs = seconds != null && seconds > 0 && seconds < 9e12
          ? (seconds * 1000).round()
          : 0;
      final name = comma < 0 ? '' : line.substring(comma + 1).trim();
      final split = name.indexOf(' - ');
      artist = split < 0 ? '' : name.substring(0, split).trim();
      title = split < 0 ? name : name.substring(split + 3).trim();
    } else if (!line.startsWith('#')) {
      final uri = _localPath.hasMatch(line) ? null : _resolve(line, base);
      if (uri != null) {
        final ext = _extension(uri);
        if (_audioExtensions.contains(ext) ||
            (ext.isEmpty &&
                (uri.hasQuery || title.isNotEmpty || line.contains('://')))) {
          if (tracks.length >= 5000) throw _playlistTooLarge;
          tracks.add(
            _track(uri, title: title, artist: artist, durationMs: durationMs),
          );
        }
      }
      // EXTINF 只属于紧随的条目，跳过无效链接时也要清空，避免串到下一首。
      title = '';
      artist = '';
      durationMs = 0;
    }
  }
  if (tracks.isEmpty) throw const _SourceError('播放列表中没有可用的 HTTPS 音乐。');
  return tracks;
}

Map<String, dynamic> _track(
  Uri uri, {
  String title = '',
  String artist = '',
  int durationMs = 0,
  String? codec,
}) {
  final name = uri.pathSegments.lastOrNull ?? '';
  final dot = name.lastIndexOf('.');
  final fallback = dot > 0 ? name.substring(0, dot) : name;
  return {
    'uri': uri.toString(),
    'title': title.isNotEmpty
        ? title
        : (fallback.isEmpty ? uri.host : fallback),
    'artist': artist,
    'codec':
        codec ?? (dot < 0 ? 'AUDIO' : name.substring(dot + 1).toUpperCase()),
    'durationMs': durationMs,
  };
}

Future<T> _withClient<T>(
  Future<T> Function(HttpClient) run, {
  Duration? deadline,
}) async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final result = run(client);
    return await (deadline == null ? result : result.timeout(deadline));
  } on _SourceError {
    rethrow;
  } on TimeoutException {
    throw const _SourceError('连接超时，请检查网络后重试。');
  } on FileSystemException {
    throw const _SourceError('无法保存音乐，请检查存储空间后重试。');
  } on Exception {
    throw const _SourceError('无法读取音乐，请检查链接和网络后重试。');
  } finally {
    client.close(force: true);
  }
}

bool _playlistPath(Uri uri) => const {'M3U', 'M3U8'}.contains(_extension(uri));

String _mime(HttpClientResponse response) =>
    response.headers
        .value(HttpHeaders.contentTypeHeader)
        ?.split(';')
        .first
        .trim()
        .toLowerCase() ??
    '';

// Follow each hop ourselves so no request can downgrade to HTTP or use credentials.
Future<(Uri, HttpClientResponse, bool)> _open(
  HttpClient client,
  Uri uri, {
  required bool probe,
}) async {
  var playlist = _playlistPath(uri);
  for (var redirects = 0; redirects <= 5; redirects++) {
    final ranged = probe && !playlist;
    final request = await client.getUrl(uri).timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (ranged) request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4095');
    final response = await request.close().timeout(_timeout);
    final status = response.statusCode;
    if (const {301, 302, 303, 307, 308}.contains(status)) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.listen(null).cancel().timeout(_timeout);
      final next = location == null ? null : _resolve(location, uri);
      if (next == null) throw _invalidLink;
      uri = next;
      playlist = playlist || _playlistPath(uri);
      continue;
    }
    if (status != 200 && !(ranged && status == 206)) {
      throw const _SourceError('无法访问该音乐，请检查链接或访问权限。');
    }
    final type = _mime(response);
    if (type == 'text/html' || type == 'application/xhtml+xml') {
      throw _invalidAudio;
    }
    playlist = playlist || type.endsWith('mpegurl') || type.endsWith('/m3u');
    if (playlist && status == 206) {
      // A MIME-only playlist was probed as audio. Never import a partial list.
      await response.listen(null).cancel().timeout(_timeout);
      continue;
    }
    if (status == 206) {
      final range =
          response.headers.value(HttpHeaders.contentRangeHeader) ?? '';
      final match = RegExp(
        r'^bytes 0-(\d+)/(\d+|\*)$',
        caseSensitive: false,
      ).firstMatch(range);
      final end = int.tryParse(match?[1] ?? '');
      final total = int.tryParse(match?[2] ?? '');
      if (end == null ||
          end < 11 ||
          end >= 4096 ||
          (total != null && total <= end) ||
          (response.contentLength >= 0 && response.contentLength != end + 1)) {
        throw _invalidAudio;
      }
    }
    return (uri, response, playlist);
  }
  throw const _SourceError('音乐链接重定向次数过多。');
}

Future<List<Map<String, dynamic>>> _readPlaylist(
  HttpClientResponse response,
  Uri uri,
) async {
  if (response.contentLength > _playlistLimit) throw _playlistTooLarge;
  final body = BytesBuilder(copy: false);
  await for (final chunk in response.timeout(_timeout)) {
    if (body.length + chunk.length > _playlistLimit) throw _playlistTooLarge;
    body.add(chunk);
  }
  if (response.contentLength >= 0 && body.length != response.contentLength) {
    throw const _SourceError('播放列表接收不完整，请重试。');
  }
  final text = utf8.decode(body.takeBytes());
  if (text.trimLeft().startsWith('<')) throw _invalidAudio;
  return parseM3u(text, uri);
}

String _identifyAudio(List<int> bytes, String type) {
  final header = String.fromCharCodes(bytes);
  if (header.startsWith('fLaC')) return 'FLAC';
  if (header.startsWith('ID3')) return type == 'audio/aac' ? 'AAC' : 'MP3';
  if (header.startsWith('OggS')) return type == 'audio/opus' ? 'OPUS' : 'OGG';
  if (header.startsWith('RIFF') && header.startsWith('WAVE', 8)) return 'WAV';
  if (header.startsWith('#!AMR\n') || header.startsWith('#!AMR-WB\n')) {
    return 'AMR';
  }
  if (header.startsWith('\x1a\x45\xdf\xa3') && type == 'audio/webm') {
    return 'WEBM';
  }
  // The same file type box appears in images (AVIF/HEIF) as well as audio.
  if (header.startsWith('ftyp', 4) &&
      (const {'M4A ', 'M4B ', 'M4P '}.contains(header.substring(8)) ||
          (type.startsWith('audio/') &&
              const {
                'isom',
                'iso2',
                'mp41',
                'mp42',
                'dash',
              }.contains(header.substring(8))))) {
    return 'M4A';
  }
  if (bytes[0] == 0xff && bytes[1] & 0xf6 == 0xf0) return 'AAC';
  // Reject UTF-16LE byte-order marks and invalid MPEG frame fields.
  if (bytes[0] == 0xff &&
      bytes[1] & 0xe0 == 0xe0 &&
      bytes[1] & 0x06 != 0 &&
      bytes[1] & 0x18 != 0x08 &&
      bytes[2] & 0xf0 != 0xf0 &&
      bytes[2] & 0x0c != 0x0c &&
      !(bytes[1] == 0xfe && bytes[3] == 0)) {
    return 'MP3';
  }
  throw _invalidAudio;
}

Future<String> _readAudio(
  HttpClientResponse response, {
  RandomAccessFile? output,
  void Function(int bytes, int total)? onProgress,
}) async {
  final type = _mime(response);
  if (!type.startsWith('audio/') &&
      !const {
        '',
        'application/octet-stream',
        'binary/octet-stream',
        'application/ogg',
        'application/mp4',
      }.contains(type)) {
    throw _invalidAudio;
  }
  final expected = response.statusCode == 206
      ? int.parse(
              response.headers
                  .value(HttpHeaders.contentRangeHeader)!
                  .split('-')[1]
                  .split('/')[0],
            ) +
            1
      : response.contentLength;
  final header = <int>[];
  final watch = Stopwatch()..start();
  var received = 0;
  String? codec;
  await for (final chunk in response.timeout(_timeout)) {
    if (watch.elapsed > const Duration(minutes: 15)) {
      throw TimeoutException(null);
    }
    if (codec == null) {
      header.addAll(chunk.take(12 - header.length));
      if (header.length == 12) {
        codec = _identifyAudio(header, type);
        if (output == null && response.statusCode != 206) return codec;
      }
    }
    received += chunk.length;
    // 分块 HTTP 200 可能没有 Content-Length，首块也未必含完整文件头。
    if (output == null && expected >= 0 && received > expected) {
      throw _invalidAudio;
    }
    if (output != null) {
      if (received > _downloadLimit) throw _fileTooLarge;
      await output.writeFrom(chunk);
      onProgress?.call(received, expected);
    }
  }
  if (codec == null || (expected >= 0 && received != expected)) {
    throw _invalidAudio;
  }
  return codec;
}

/// 下载不超过 512 MiB 的 HTTPS 音频。进度按字节回调，未知总长度时总数为 -1。
/// Writes to a unique sibling of [target] so only the final rename publishes it.
Future<void> downloadAudio(
  Uri uri,
  File target, {
  void Function(int bytes, int total)? onProgress,
}) async {
  if (_resolve(uri.toString()) == null) throw _invalidLink;
  await _withClient((client) async {
    final (_, response, playlist) = await _open(client, uri, probe: false);
    if (playlist) throw _invalidAudio;
    if (response.contentLength > _downloadLimit) throw _fileTooLarge;
    final suffix = Random.secure().nextInt(1 << 32);
    final temp = File('${target.path}.$suffix.part');
    await temp.create(recursive: true, exclusive: true);
    try {
      final output = await temp.open(mode: FileMode.write);
      try {
        await _readAudio(response, output: output, onProgress: onProgress);
        await output.flush();
      } finally {
        await output.close();
      }
      await temp.rename(target.path);
    } catch (_) {
      await temp.delete();
      rethrow;
    }
  });
}

/// 在 30 秒内探测 HTTPS 音源。直链按文件头识别格式，普通 M3U 按重定向后的地址解析。
/// 链接无效或请求失败时抛出 [FormatException]，错误消息不含请求地址。
Future<List<Map<String, dynamic>>> fetchSource(String url) async {
  final uri = _resolve(url.trim());
  if (uri == null) throw _invalidLink;
  return _withClient((client) async {
    final (resolved, response, playlist) = await _open(
      client,
      uri,
      probe: true,
    );
    if (playlist) return _readPlaylist(response, resolved);
    return [_track(resolved, codec: await _readAudio(response))];
  }, deadline: const Duration(seconds: 30));
}
