import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/network_source.dart';

final _safeError = throwsA(
  isA<FormatException>()
      .having((e) => e.message, 'message', matches(RegExp('[一-龥]')))
      .having((e) => e.toString(), 'visible error', isNot(contains('private'))),
);

void main() {
  final base = Uri.parse('https://music.example/lists/mix.m3u8?key=private');

  test('a chunked HTTP 200 response can split its file signature', () async {
    final tracks = await _withHttp(
      (_) => _Reply(['fL', 'aC0123456789']),
      () => fetchSource('https://music.example/audio'),
    );
    expect(tracks.single['codec'], 'FLAC');
  });

  test(
    'a ranged GET detects audio across chunks even without an extension',
    () async {
      final url = 'https://music.example/download?key=private';
      final tracks = await _withHttp((request) {
        expect(request.uri.toString(), url);
        expect(request.headers.value('range'), startsWith('bytes=0-'));
        return _Reply(
          ['fL', 'aC01234567890123456789'],
          statusCode: 206,
          headers: {
            'content-type': 'application/octet-stream',
            'content-range': 'bytes 0-23/24',
          },
        );
      }, () => fetchSource(url));
      expect(tracks.single, {
        'uri': url,
        'title': 'download',
        'artist': '',
        'codec': 'FLAC',
        'durationMs': 0,
      });
    },
  );

  test(
    'root audio endpoints have safe display names and identifiable formats',
    () async {
      const url = 'https://music.example/?key=private';
      for (final sample in {
        'MP3': 'ID3abcdefghij',
        'WAV': 'RIFFabcdWAVE',
        'M4A': '\x00\x00\x00\x18ftypM4A ',
        'OGG': 'OggSabcdefgh',
        'AMR': '#!AMR\nabcdef',
      }.entries) {
        final tracks = await _withHttp(
          (_) => _Reply([sample.value]),
          () => fetchSource(url),
        );
        expect(tracks.single['codec'], sample.key);
        expect(tracks.single['title'], 'music.example');
      }
      await expectLater(
        _withHttp(
          (_) => _Reply(['\x00\x00\x00\x18ftypavif']),
          () => fetchSource(url),
        ),
        _safeError,
      );
    },
  );

  test(
    'a redirected playlist resolves songs against the final HTTPS URL',
    () async {
      final tracks = await _withHttp((request) {
        expect(request.followRedirects, isFalse);
        expect(request.headers.value('range'), isNull);
        if (request.uri == base) {
          return _Reply(
            [],
            statusCode: 302,
            headers: {'location': '../new/mix.m3u'},
          );
        }
        expect(request.uri.toString(), 'https://music.example/new/mix.m3u');
        return _Reply(
          ['#EXTM3U\n#EXTINF:2,你好\n', 'track.mp3'],
          headers: {'content-type': 'audio/x-mpegurl; charset=UTF-8'},
        );
      }, () => fetchSource(base.toString()));
      expect(tracks.single['uri'], 'https://music.example/new/track.mp3');
      expect(tracks.single['title'], '你好');
    },
  );

  test(
    'playlist responses must be complete, bounded, and free of HTML',
    () async {
      for (final reply in [
        _Reply(['track.mp3'], contentLength: 100),
        _Reply(['track.mp3'], contentLength: 3 * 1024 * 1024),
        _Reply(['track.mp3\n', '#${'x' * (2 * 1024 * 1024)}']),
        _Reply(['  <!doctype html>\ntrack.mp3\n']),
      ]) {
        await expectLater(
          _withHttp((_) => reply, () => fetchSource(base.toString())),
          _safeError,
        );
      }
    },
  );

  test(
    'invalid URLs, authentication and insecure redirects never reach the next host',
    () async {
      final requested = <Uri>[];
      for (final url in [
        'http://music.example/track.mp3?private',
        'https://name:private@music.example/track.mp3',
        'https://music.example:abc/song.mp3?private',
        'file:///sdcard/private.mp3',
        r'C:\music\private.mp3',
        'https://bad host/track.mp3?private',
        'https://music.example/%FF?private',
      ]) {
        await expectLater(
          _withHttp((request) {
            requested.add(request.uri);
            return _Reply([]);
          }, () => fetchSource(url)),
          _safeError,
        );
      }
      expect(requested, isEmpty);
      for (final to in [
        'http://cdn.example/file',
        'https://private@cdn.example/file',
      ]) {
        await expectLater(
          _withHttp((request) {
            requested.add(request.uri);
            return _Reply([], statusCode: 307, headers: {'location': to});
          }, () => fetchSource(base.toString())),
          _safeError,
        );
      }
      expect(requested, [base, base]);
    },
  );

  test(
    'HTML, incomplete ranges, HTTP errors and transport exceptions are safe',
    () async {
      const url = 'https://music.example/audio.mp3?key=private';
      const audio = 'ID3abcdefghijklmno';
      for (final _Respond reply in [
        (_) => _Reply(
          ['<html>private</html>'],
          headers: {'content-type': 'audio/mpeg'},
        ),
        (_) => _Reply([audio], headers: {'content-type': 'text/html'}),
        (_) => _Reply([audio], statusCode: 403),
        (_) => _Reply(
          [audio],
          statusCode: 206,
          headers: {'content-range': 'bytes 0-4095/10000'},
        ),
        (_) => _Reply(
          ['\x00\x00\x00\x18ftypisom'],
          headers: {'content-type': 'application/octet-stream'},
        ),
        (_) => _Reply(
          [],
          raw: [0xff, 0xfe, 60, 0, 104, 0, 116, 0, 109, 0, 108, 0],
        ),
        (_) => _Reply(
          [audio],
          statusCode: 206,
          headers: {'content-range': 'bytes 10-27/128'},
        ),
        (_) => _Reply([audio], headers: {'content-type': 'application/json'}),
        (_) => _Reply(['#EXTM3U\n#EXT-X-VERSION:3\nfile.aac']),
        (_) => _Reply(['ID3']),
        (_) => throw const HttpException(url),
        (_) => throw TimeoutException(url),
      ]) {
        await expectLater(_withHttp(reply, () => fetchSource(url)), _safeError);
      }
    },
  );

  test(
    'downloads publish a complete file and clean up failed transfers',
    () async {
      const name = 'cache/song.mp3';
      const first = 'ID3abcdefghijklm';
      final files = <String, List<int>>{
        name: [1, 2, 3],
      };
      final song = Uri.parse('https://music.example/a.mp3?key=private');
      final progress = <int>[];
      Future<void> download(_Reply reply) => IOOverrides.runZoned(
        () => _withHttp(
          (request) {
            expect(request.headers.value('range'), isNull);
            return reply;
          },
          () => downloadAudio(
            song,
            File(name),
            onProgress: (count, total) => progress.add(count),
          ),
        ),
        createFile: (path) => _MemoryFile(path, files),
      );
      for (final reply in [
        _Reply(['<html>private</html>']),
        _Reply([first], statusCode: 206),
        _Reply([first], contentLength: 100),
        _Reply([first], streamError: TimeoutException('private')),
        _Reply([first], streamError: const SocketException('private')),
        _Reply([first], contentLength: 1024 * 1024 * 1024),
      ]) {
        await expectLater(download(reply), _safeError);
        expect(files, {
          name: [1, 2, 3],
        });
      }
      await download(_Reply(['ID', '3abcdefghijklm', 'next']));
      expect(files, {name: utf8.encode('${first}next')});
      expect(progress.last, utf8.encode('${first}next').length);
    },
  );

  test('M3U resolves paths and applies EXTINF only to the next song', () {
    const text =
        '﻿#EXTM3U\r\n'
        '#EXTINF:123.456,歌手 - 歌名, 现场版\r\n'
        '# comment\r\n'
        '../music/01.FLAC?sig=a%2Bb\r\n'
        'track%202.mp3\r\n'
        '#EXTINF:-1,独唱\r\n'
        'https://cdn.example/path/file.m4a';
    expect(parseM3u(text, base), [
      {
        'uri': 'https://music.example/music/01.FLAC?sig=a%2Bb',
        'title': '歌名, 现场版',
        'artist': '歌手',
        'codec': 'FLAC',
        'durationMs': 123456,
      },
      {
        'uri': 'https://music.example/lists/track%202.mp3',
        'title': 'track 2',
        'artist': '',
        'codec': 'MP3',
        'durationMs': 0,
      },
      {
        'uri': 'https://cdn.example/path/file.m4a',
        'title': '独唱',
        'artist': '',
        'codec': 'M4A',
        'durationMs': 0,
      },
    ]);
  });

  test('playlists refuse HLS, excessive content, and non-finite duration', () {
    for (final text in [
      '#EXTM3U\n#EXT-X-TARGETDURATION:8\n#EXTINF:8,\nsegment.aac',
      'file.mp3\n#ext-x-stream-inf:BANDWIDTH=200000\nsub.m3u8',
      '#${'x' * (2 * 1024 * 1024)}\nsong.mp3',
      'song.mp3\n' * 5001,
      '#EXTM3U\n',
    ]) {
      expect(() => parseM3u(text, base), _safeError);
    }
    expect(
      parseM3u('#EXTINF:1e308,名字\nsong.mp3', base).single['durationMs'],
      0,
    );
  });

  test('M3U skips unsafe entries without carrying their metadata forward', () {
    const unsafe = [
      'http://music.example/a.mp3?key=private',
      'https://name:private@music.example/a.mp3',
      'file:///music/song.mp3',
      'content://media/music/song.mp3',
      r'C:\Music\song.mp3',
      r'\\server\share\song.mp3',
      '/storage/emulated/0/Music/song.mp3',
      'https://music.example:99999/a.mp3',
      'https://music.example/%FF.mp3?key=private',
      'nested.m3u8',
      '<html>private</html>',
    ];
    final lines = unsafe.join('\n');
    expect(() => parseM3u(lines, base), _safeError);
    final track = parseM3u(
      '#EXTINF:10,old\n$lines\n/music/new.mp3',
      base,
    ).single;
    expect(track['uri'], 'https://music.example/music/new.mp3');
    expect(track['title'], 'new');
    expect(track['durationMs'], 0);
    expect(
      () => parseM3u('ok.mp3', Uri.parse('http://a.example/?private')),
      _safeError,
    );
  });
}

// Keep HTTP fixtures in this zone only. No sockets, certificates, or servers.
typedef _Respond = _Reply Function(_Request);

Future<T> _withHttp<T>(_Respond respond, Future<T> Function() run) =>
    HttpOverrides.runZoned(run, createHttpClient: (_) => _Client(respond));

class _Client extends Fake implements HttpClient {
  _Client(this.respond);
  final _Respond respond;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request(url, respond);

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.uri, this.respond);
  final _Respond respond;
  @override
  final Uri uri;
  @override
  final headers = _Headers({});
  @override
  bool followRedirects = true;

  @override
  Future<HttpClientResponse> close() async => respond(this);
}

class _Headers extends Fake implements HttpHeaders {
  _Headers(this.values);
  final Map<String, String> values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => values[name.toLowerCase()];
}

class _Reply extends Stream<List<int>> implements HttpClientResponse {
  _Reply(
    this.chunks, {
    this.statusCode = 200,
    Map<String, String> headers = const {},
    this.contentLength = -1,
    this.streamError,
    this.raw,
  }) : headers = _Headers(headers);
  final List<int>? raw;
  final Object? streamError;
  final List<String> chunks;

  Stream<List<int>> _body() async* {
    if (raw != null) yield raw!;
    yield* Stream.fromIterable(chunks.map(utf8.encode));
    if (streamError != null) throw streamError!;
  }

  @override
  final int statusCode;
  @override
  final int contentLength;
  @override
  final _Headers headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _body().listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryFile extends Fake implements File, RandomAccessFile {
  _MemoryFile(this.path, this.files);
  @override
  final String path;
  final Map<String, List<int>> files;

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) async {
    files[path] = [];
    return this;
  }

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async => this;

  @override
  Future<RandomAccessFile> writeFrom(
    List<int> bytes, [
    int start = 0,
    int? end,
  ]) async {
    files[path]!.addAll(bytes.sublist(start, end));
    return this;
  }

  @override
  Future<RandomAccessFile> flush() async => this;
  @override
  Future<void> close() async {}
  @override
  Future<File> rename(String newPath) async {
    files[newPath] = files.remove(path)!;
    return _MemoryFile(newPath, files);
  }

  @override
  Future<File> delete({bool recursive = false}) async {
    files.remove(path);
    return this;
  }
}
