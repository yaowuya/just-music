import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_music/cover_art.dart';

void main() {
  // The 12 spec/cover-cases.json inputs, including identical tags with two IDs.
  const vectors = [
    ('Free Fall', 'LÜNE', 'In Orbit', 3832569631, 2, 3),
    ('橘色日落', '岸屿', '橘色日落', 1117939312, 0, 1),
    ('Chrome', 'KAIRO', 'Silver Lines', 1553929763, 1, 1),
    ('春日来信', '林野', '四月手记', 1138620183, 1, 1),
    ('潮汐', '蓝色公路', '月面海岸', 1384699876, 0, 1),
    ('Slow Motion', 'Mia Lin', 'Slow Motion', 3155088572, 6, 9),
    ('Night Drive', 'NEON 95', 'After Hours', 1736295117, 4, 0),
    ('夏夜', '未知艺人', '', 560383221, 6, 1),
    ('Free Fall', '未知艺人', '', 3462764358, 4, 5),
    ('  我   的 歌', '未知艺人', '', 2280997416, 5, 0),
    ('我的歌 — 现场版', '未知艺人', '', 2334614056, 5, 4),
    ('我的歌 — 现场版', '未知艺人', '', 2334614056, 5, 4),
  ];
  for (final (index, vector) in vectors.indexed) {
    final (title, artist, album, seed, kind, color) = vector;
    test('cover case ${index + 1} $title', () {
      final key = CoverKey(title: title, artist: artist, album: album);
      expect((key.seed, key.kind, key.color), (seed, kind, color));
      expect(key.palette, hasLength(5));
    });
  }

  test('normalizes compatibility forms, combining marks and UTF-16 pairs', () {
    final key = CoverKey(
      title: 'Café\t\nＬＩＶＥ  ',
      artist: 'ＡＲＴＩＳＴ　\u{1D11E}',
      album: ' \t　',
      albumArtist: 'ignored',
    );
    expect((key.seed, key.kind, key.color), (431246542, 6, 11));
    expect(key.palette, const [
      Color(0xff0b283d),
      Color(0xff11448b),
      Color(0xff077fb3),
      Color(0xff49cde0),
      Color(0xffceedfc),
    ]);
  });

  test('uses Unicode lowercase for dotted I and word-final sigma', () {
    final key = CoverKey(title: 'ΟΣ', artist: 'İSTANBUL');
    expect((key.seed, key.kind, key.color), (2995476592, 3, 6));
  });

  test('tracks on the same tagged album use its album artist', () {
    for (final track in ['one', 'two']) {
      final key = CoverKey(
        title: track,
        artist: track,
        album: 'Ｔｏｄａｙ   Vol. １',
        albumArtist: 'Various Artists',
      );
      expect((key.seed, key.kind, key.color), (2372121842, 6, 9));
    }
  });

  // Mean brightness of 128-unit cells from design/auto. The JPEGs for 0, 1
  // and 4 scale the 640-unit layout twice (162 px/cell). The other samples
  // have a rotated copy across the right half, so compare the clean left
  // columns (144 px/cell). The Flutter artwork uses the original JS geometry.
  const references = [
    [106, 102, 87, 140, 127, 33, 44, 33, 120, 56, 155, 48, 177, 34, 32, 63],
    [
      107,
      128,
      149,
      123,
      142,
      205,
      234,
      191,
      142,
      158,
      196,
      180,
      89,
      79,
      96,
      116,
    ],
    [14, 24, 33, 127, 46, 104, 30, 112],
    [226, 221, 220, 164, 204, 130, 213, 168],
    [50, 48, 40, 37, 99, 117, 58, 115, 133, 188, 156, 189, 125, 142, 65, 118],
    [175, 181, 198, 190, 211, 194, 206, 200],
    [15, 21, 90, 135, 33, 98, 27, 42],
  ];
  for (final (index, reference) in references.indexed) {
    testWidgets('preview sample $index matches its design image', (
      tester,
    ) async {
      final key = CoverKey.demo(index: index, album: vectors[index].$3);
      expect(
        (key.seed, key.kind, key.color),
        (vectors[index].$4, index, index),
      );
      final pixels = await _render(tester, key);
      final columns = reference.length ~/ 4;
      final sums = List.filled(reference.length, 0);
      for (var y = 0; y < 4 * 40; y++) {
        for (var x = 0; x < columns * 40; x++) {
          sums[(y ~/ 40) * columns + x ~/ 40] += _brightness(pixels, x, y);
        }
      }
      for (final (i, expected) in reference.indexed) {
        // Allow less than 5% for JPEG compression, shading and antialiasing.
        expect(sums[i] / 1600, closeTo(expected, 12), reason: 'cell $i');
      }
    });
  }

  // Single-track seeds selected to exercise each pattern in token order.
  const titles = ['0', '9', '5', '14', '6', '4', '1'];
  for (final (kind, title) in titles.indexed) {
    testWidgets('pattern $kind paints a complete square with contrast', (
      tester,
    ) async {
      final key = CoverKey(title: title, artist: 'a');
      expect(key.kind, kind);
      final pixels = await _render(tester, key);
      expect(pixels.length, 200 * 200 * 4);
      final values = <int>[];
      for (var y = 0; y < 200; y += 5) {
        for (var x = 0; x < 200; x += 5) {
          expect(pixels[(y * 200 + x) * 4 + 3], 255);
          values.add(_brightness(pixels, x, y));
        }
      }
      values.sort();
      expect(values[values.length - 16] - values[15], greaterThan(55));
    });
  }

  testWidgets('vinyl labels zoom into the print, leaving other art unchanged', (
    tester,
  ) async {
    final disc = CoverKey(title: titles[0], artist: 'a');
    final sleeve = await _render(tester, disc);
    final label = await _render(tester, disc, label: true);
    // Sample across several grooves to avoid hitting a single bright glint.
    double upperPrint(Uint8List image) {
      var sum = 0;
      for (var y = 51; y < 61; y++) {
        for (var x = 95; x < 105; x++) {
          sum += _brightness(image, x, y);
        }
      }
      return sum / 100;
    }

    expect(upperPrint(sleeve), lessThan(80));
    expect(upperPrint(label), greaterThan(90));
    expect(_brightness(sleeve, 109, 100), greaterThan(90));
    expect(_brightness(label, 109, 100), lessThan(80));

    final sunset = CoverKey(title: titles[1], artist: 'a');
    final original = await _render(tester, sunset);
    // The first seeded ridge crosses the sun at row 87 in this 200 px crop.
    expect(_brightness(original, 105, 68), greaterThan(205));
    expect(_brightness(original, 105, 88), lessThan(200));
    expect(_brightness(original, 105, 198), lessThan(65));
    expect(await _render(tester, sunset, label: true), orderedEquals(original));
  });

  testWidgets('reuses images at each size and evicts old thumbnails', (
    tester,
  ) async {
    final retained = <ui.Image>{};
    final onCreate = ui.Image.onCreate;
    final onDispose = ui.Image.onDispose;
    ui.Image.onCreate = (image) {
      retained.add(image);
      onCreate?.call(image);
    };
    ui.Image.onDispose = (image) {
      retained.remove(image);
      onDispose?.call(image);
    };
    addTearDown(() {
      ui.Image.onCreate = onCreate;
      ui.Image.onDispose = onDispose;
    });

    final key = CoverKey(title: 'resolution', artist: 'test');
    for (final size in [48.0, 120.0, 200.0, 48.0]) {
      await tester.pumpWidget(
        Center(
          child: SizedBox.square(dimension: size, child: GeneratedCover(key)),
        ),
      );
    }
    expect(
      retained.map((image) => image.width),
      unorderedEquals([144, 300, 720]),
    );
    final oldest = retained.firstWhere((image) => image.width == 300);
    final covers = <Widget>[];
    for (var n = 0; covers.length < 161; n++) {
      final thumbnail = CoverKey(title: 'cache$n', artist: 'test');
      if (thumbnail.kind == 6) {
        covers.add(
          SizedBox.square(dimension: 18, child: GeneratedCover(thumbnail)),
        );
      }
    }
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(children: covers),
      ),
    );
    expect(retained, hasLength(160));
    expect(oldest.debugDisposed, isTrue);
  });
}

Future<Uint8List> _render(
  WidgetTester tester,
  CoverKey key, {
  bool label = false,
}) async {
  await tester.pumpWidget(
    Center(
      child: SizedBox.square(
        dimension: 200,
        child: GeneratedCover(key, label: label),
      ),
    ),
  );
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.descendant(
      of: find.byType(GeneratedCover),
      matching: find.byType(RepaintBoundary),
    ),
  );
  final image = boundary.toImageSync();
  try {
    final data = await tester.runAsync(() => image.toByteData());
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

int _brightness(Uint8List pixels, int x, int y) {
  final offset = (y * 200 + x) * 4;
  return (pixels[offset] + pixels[offset + 1] + pixels[offset + 2]) ~/ 3;
}
