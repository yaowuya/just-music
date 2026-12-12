import 'dart:math' show cos, pi, sin;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// 按专辑艺人和专辑名生成可复用的封面键。没有专辑标签时改用艺人和曲名。
/// Pass the actual album tag in [album], leaving it empty for untagged tracks.
@immutable
final class CoverKey {
  CoverKey({
    required String title,
    required String artist,
    String album = '',
    String albumArtist = '',
  }) : _sample = null,
       seed = _fingerprint(
         album.trim().isEmpty
             ? 'single|$artist|$title'
             : 'album|$albumArtist|$album',
       );

  /// Only the seven numbered preview tracks override their pattern and palette.
  CoverKey.demo({required int index, required String album})
    : _sample = RangeError.checkValueInInterval(index, 0, 6, 'index'),
      seed = _fingerprint('album||$album');

  final int? _sample;
  final int seed;
  int get kind => _sample ?? seed % 7;
  int get color => _sample ?? (seed >>> 10) % _palettes.length;
  List<Color> get palette => _palettes[color];

  @override
  bool operator ==(Object other) =>
      other is CoverKey && seed == other.seed && _sample == other._sample;

  @override
  int get hashCode => Object.hash(seed, _sample);

  static final _spaces = RegExp(r'\s+');
  static final _finalSigma = RegExp(
    r'(?<=\p{Cased}\p{Case_Ignorable}*)Σ(?!\p{Case_Ignorable}*\p{Cased})',
    unicode: true,
  );

  static int _fingerprint(String input) {
    // Dart uses simple lowercase mappings. JavaScript also expands dotted I
    // and distinguishes Greek sigma at the end of a word.
    var text = unorm.nfkc(input).trim().replaceAll('İ', 'i̇');
    if (text.contains('Σ')) text = text.replaceAll(_finalSigma, 'ς');
    final key = text.toLowerCase().replaceAll(_spaces, ' ');
    // Match Math.imul and charCodeAt in the reference, including surrogate pairs.
    var h = 2166136261;
    for (final unit in key.codeUnits) {
      h = ((h ^ unit) * 16777619).toUnsigned(32);
    }
    h = ((h ^ (h >>> 16)) * 0x7feb352d).toUnsigned(32);
    h = ((h ^ (h >>> 15)) * 0x846ca68b).toUnsigned(32);
    return h ^ (h >>> 16);
  }
}

/// 在父组件限定的尺寸内绘制并缓存封面。[label] 为真时，黑胶图案只显示中心唱标。
class GeneratedCover extends StatelessWidget {
  const GeneratedCover(this.coverKey, {super.key, this.label = false});

  final CoverKey coverKey;
  final bool label;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _CoverPainter(coverKey, label),
    ),
  );
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.key, this.label);

  final CoverKey key;
  final bool label;

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) =>
      key != oldDelegate.key || label != oldDelegate.label;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // The library rows, grid tiles and player use distinct raster sizes.
    final pixels = label || size.shortestSide > 180
        ? 720
        : size.shortestSide > 64
        ? 300
        : 144;
    final image = _image(key, pixels);
    final side = pixels / (label && key.kind == 0 ? 3.9 : 1);
    final source = Rect.fromCenter(
      center: Offset(pixels / 2, pixels / 2),
      width: side,
      height: side,
    );
    canvas.drawImageRect(image, source, Offset.zero & size, Paint());
  }

  // Insertion order gives LRU eviction. Limit pixel storage too, since 160
  // full-size player covers would otherwise occupy more than 300 MiB.
  static const _version = 1;
  static const _maxPixels = 32 * 1024 * 1024 ~/ 4;
  static final _cache = <(int, CoverKey, int), ui.Image>{};
  static int _pixels = 0;

  static ui.Image _image(CoverKey key, int size) {
    final id = (_version, key, size);
    var image = _cache.remove(id);
    if (image == null) {
      image = _Artwork(key).render(size);
      _pixels += size * size;
      while (_cache.length >= 160 || _pixels > _maxPixels) {
        final stale = _cache.remove(_cache.keys.first)!;
        _pixels -= stale.width * stale.height;
        stale.dispose();
      }
    }
    return _cache[id] = image;
  }
}

/// The same 640-unit geometry and random sequence are used at every size.
class _Artwork {
  _Artwork(CoverKey key)
    : _random = _sequence(key.seed),
      kind = key.kind,
      deep = key.palette[0],
      shade = key.palette[1],
      tone = key.palette[2],
      pop = key.palette[3],
      cream = key.palette[4];

  static const _tau = pi * 2;
  static const _square = Rect.fromLTWH(0, 0, 640, 640);
  final Color deep, shade, tone, pop, cream;
  final int kind;
  final double Function() _random;
  late final Canvas canvas;

  static double Function() _sequence(int state) => () {
    state = (state * 1664525 + 1013904223).toUnsigned(32);
    return state / 4294967296;
  };

  /// 每个实例只绘制一次，返回的图像由封面缓存接管并在淘汰时释放。
  ui.Image render(int size) {
    final recorder = ui.PictureRecorder();
    canvas = Canvas(recorder)
      ..save()
      ..scale(size / 640);
    switch (kind) {
      case 0:
        _vinyl();
      case 1:
        _sunset();
      case 2:
        _metal();
      case 3:
        _petals();
      case 4:
        _waves();
      case 5:
        _glass();
      case 6:
        _slats();
    }
    canvas.restore();
    _grain(size);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size, size);
    picture.dispose();
    return image;
  }

  static final _stops = <int, List<double>>{};
  static List<double> _positions(int n) =>
      _stops.putIfAbsent(n, () => List.generate(n, (i) => i / (n - 1)));

  Paint _linear(double x, double y, double u, double v, List<Color> colors) =>
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x, y),
          Offset(u, v),
          colors,
          _positions(colors.length),
        );

  Paint _glow(double x, double y, double radius, List<Color> colors) => Paint()
    ..shader = ui.Gradient.radial(
      Offset(x, y),
      radius,
      colors,
      _positions(colors.length),
    );

  void _fill(Paint paint) => canvas.drawRect(_square, paint);

  void _base() {
    _fill(_linear(100, 0, 540, 640, [shade, tone, pop, cream]));
    _fill(_glow(60, 530, 510, [cream.withAlpha(0xda), cream.withAlpha(0)]));
  }

  void _vinyl() {
    _base();
    _fill(_glow(590, 50, 580, [pop.withAlpha(0xcd), tone.withAlpha(0)]));
    canvas.translate(320, 316);
    canvas.drawCircle(
      const Offset(0, 640 * .041),
      249,
      Paint()
        ..color = const Color(0x7708102b)
        ..maskFilter = const ui.MaskFilter.blur(
          ui.BlurStyle.normal,
          640 * .033,
        ),
    );
    canvas.drawCircle(
      Offset.zero,
      249,
      Paint()..color = const Color(0xff03040a),
    );
    const sheen = [
      Color(0xff080910),
      Color(0xff161824),
      Color(0xff11121a),
      Color(0xff04050b),
      Color(0xff232632),
      Color(0xff41495c),
      Color(0xff101119),
      Color(0xff070711),
      Color(0xff09090d),
      Color(0xff171723),
      Color(0xff07080c),
      Color(0xff353c50),
      Color(0xff14151d),
      Color(0xff07080b),
      Color(0xff080910),
    ];
    canvas.save();
    // The reference sheen starts at the top. Flutter sweeps from the right.
    canvas.rotate(-pi / 2 - .56 + _random() * .45);
    canvas.drawCircle(
      Offset.zero,
      248,
      Paint()
        ..shader = ui.Gradient.sweep(
          Offset.zero,
          sheen,
          _positions(sheen.length),
        ),
    );
    canvas.restore();

    final groove = Paint()..style = PaintingStyle.stroke;
    void ring(double radius, double width, Color color) {
      canvas.drawCircle(
        Offset.zero,
        radius,
        groove
          ..strokeWidth = width
          ..color = color,
      );
    }

    ring(247, 1.2, const Color(0xffb3bcca));
    ring(244, 4, const Color(0x88000000));
    for (var r = 101.0; r < 239; r += 2.8) {
      ring(r, .7, Color.fromRGBO(191, 207, 247, .08 + .22 * _random()));
    }
    for (final r in const [106.0, 135.0, 181.0, 207.0, 232.0]) {
      ring(r, 2.4, const Color(0x77000000));
      ring(r + 1.6, .8, const Color(0x44ffffff));
    }
    ring(94, 1.4, const Color(0xff555862));
    canvas.drawCircle(
      Offset.zero,
      85,
      _linear(-70, -40, 70, 48, [cream, pop, tone]),
    );
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 85)),
    );
    canvas.rotate(_random() * 1.6 - 1.2);
    groove
      ..strokeWidth = 1.45
      ..color = shade.withAlpha(0xbe);
    for (var i = -86.0; i < 86; i += 4) {
      final line = Path()
        ..moveTo(-90, i)
        ..cubicTo(10, i * .18 - 46, 18, i * 1.25 + 35, 91, i * .8);
      canvas.drawPath(line, groove);
    }
    canvas.restore();
    canvas.drawCircle(Offset.zero, 10, Paint()..color = deep);
    canvas.drawCircle(Offset.zero, 7, Paint()..color = cream);
  }

  void _sunset() {
    _fill(_linear(0, 0, 0, 510, [shade, tone, pop, cream]));
    final x = 260 + _random() * 150, y = 234 + _random() * 68;
    _fill(_glow(x, y, 330, [cream.withAlpha(0x91), cream.withAlpha(0)]));
    canvas.drawCircle(
      Offset(x, y),
      122 + _random() * 38,
      _linear(x, y - 145, x, y + 106, [cream, const Color(0xfffffcdb), cream]),
    );
    final layers = [
      tone.withAlpha(0x99),
      tone,
      shade.withAlpha(0xc0),
      shade,
      deep.withAlpha(0xbf),
      deep,
      const Color(0xff10111e),
    ];
    for (final (j, color) in layers.indexed) {
      final phase = _random() * 6, shift = _random() * 12;
      final contour = Path()..moveTo(0, 660);
      for (var t = 0.0; t <= 642; t += 2) {
        final height =
            337 +
            44 * j +
            54 * cos(t * .007 + phase) +
            14 * sin(t * .022 + shift) +
            3 * sin(t * .065 + shift) +
            1.5 * sin(t * .21 + phase) +
            _random() * 3;
        contour.lineTo(t, height);
      }
      contour
        ..lineTo(642, 660)
        ..close();
      canvas.drawPath(contour, Paint()..color = color);
    }
  }

  void _metal() {
    _fill(
      _linear(50, 20, 550, 640, [
        const Color(0xff090a11),
        deep,
        const Color(0xff07070b),
      ]),
    );
    _fill(_glow(420, 275, 390, [shade.withAlpha(0x77), deep.withAlpha(0)]));
    canvas.translate(320, 320);
    canvas.rotate(-.62 + _random() * .45);
    final q = .56 + _random() * .3;
    final body = Paint()..color = const Color(0x900b0c13);
    const white = Color(0xffffffff);
    final chrome = [
      shade,
      white,
      tone,
      deep,
      cream,
      const Color(0xffa9bbd7),
      white,
      shade,
    ];
    for (var i = 0; i <= 202; i++) {
      final t = i / 202 * _tau;
      final r = 147 + 43 * cos(3 * t + .7), a = 102 + sin(t * 3) * 33;
      canvas.save();
      canvas.translate(r * cos(t), r * sin(t) * q);
      canvas.rotate(t + .56 * cos(t * 3 + .4));
      final bounds = Rect.fromLTRB(-a, -64, a, 64);
      canvas.drawOval(bounds, body);
      canvas.drawOval(
        bounds,
        _linear(-a, -34, a, 34, chrome)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      canvas.restore();
    }
  }

  void _petals() {
    _fill(_linear(0, 0, 600, 640, [cream, pop, cream]));
    canvas.translate(315 + _random() * 20, 318);
    canvas.rotate(_random() * _tau);
    final count = 10 + (6 * _random()).floor();
    for (var i = 0; i < count; i++) {
      canvas.rotate(_tau / count);
      final h = 248 + 24 * sin(i * _tau / count * 3);
      final w = h * 2.5 / count;
      final petal = Path()
        ..moveTo(0, 0)
        ..cubicTo(-w * .39, -85, -w * 2, -h + 2, 5, -h)
        ..cubicTo(w * 1.32, -h + 2, w * .88, -162, 0, 0);
      canvas.drawPath(
        petal,
        _linear(-w, -100, w, -185, [deep, shade, tone, pop]),
      );
    }
    canvas.drawCircle(
      Offset.zero,
      58,
      _glow(-14, -16, 73, [cream, const Color(0xffffc844), tone, shade]),
    );
  }

  void _waves() {
    _fill(_linear(300, 0, 300, 640, [deep, shade, deep]));
    _fill(_glow(120, 260, 390, [tone.withAlpha(0xc7), deep.withAlpha(0)]));
    final f = _random() * 2 + 1;
    final stroke = _linear(0, 0, 640, 0, [tone, cream, pop, cream, tone])
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    for (var k = 0; k < 2; k++) {
      for (var i = 0; i <= 105; i++) {
        final r = i / 105, y = 160 + k * 147 + i * 1.73;
        final line = Path()
          ..moveTo(-5, y + 80 * sin(r * 3.2))
          ..cubicTo(
            205,
            -155 + 860 * r,
            360,
            695 - 553 * r,
            646,
            150 + k * 202 + 130 * sin(r * 4.1 + f),
          );
        stroke.color = Color.fromRGBO(255, 255, 255, .28 + .66 * sin(pi * r));
        canvas.drawPath(line, stroke);
      }
    }
  }

  void _glass() {
    _base();
    _fill(_glow(65, 172, 524, [cream.withAlpha(0xbb), pop.withAlpha(0)]));
    canvas.translate(328, 320);
    canvas.rotate(_random() * 1.4 - .7);
    const bounds = Rect.fromLTRB(-123, -166, 123, 166);
    final glass = _linear(-110, -120, 125, 130, [
      const Color(0xffffffff),
      pop.withAlpha(0xda),
      tone.withAlpha(0xab),
      shade.withAlpha(0xb8),
      cream.withAlpha(0xde),
    ]);
    final edge = Paint()
      ..color = const Color(0x99ffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.rotate(i * _tau / 5);
      canvas.translate(0, -109);
      canvas.drawOval(bounds, glass);
      canvas.drawOval(bounds, edge);
      canvas.restore();
    }
    canvas.drawCircle(
      const Offset(-6, 4),
      78,
      _glow(-34, -28, 100, [cream, pop, tone, shade]),
    );
  }

  void _slats() {
    _fill(
      _linear(0, 20, 640, 620, [
        const Color(0xff0b0b0c),
        deep,
        const Color(0xff11110d),
      ]),
    );
    canvas.translate(320, 320);
    canvas.rotate(-.79 + (_random() - .5) * .55);
    final light = _linear(-241, 0, 254, 0, [shade, tone, pop, cream]);
    for (var i = 0; i < 13; i++) {
      final f = i / 12, r = 254 - 89 * sin(f * pi);
      canvas.save();
      canvas.translate(0, (f - .5) * 444);
      canvas.rotate(.65 * cos(f * pi));
      canvas.drawOval(Rect.fromLTRB(-r, -26, r, 26), light);
      canvas.restore();
    }
  }

  void _grain(int size) {
    // Shift the shared noise textures using the post-drawing random sequence.
    // No pixel readback or per-pixel Dart loop is needed while scrolling.
    final grain = kind == 1 ? _sunsetGrain : _regularGrain;
    final x = (_random() * _tileSize).floorToDouble();
    final y = (_random() * _tileSize).floorToDouble();
    canvas.translate(-x, -y);
    final area = Rect.fromLTWH(x, y, size.toDouble(), size.toDouble());
    final paint = Paint()..shader = grain.dark;
    // abs(max(channel, n) - n) clamps each negative offset at black.
    canvas.drawRect(area, paint..blendMode = BlendMode.lighten);
    canvas.drawRect(area, paint..blendMode = BlendMode.difference);
    canvas.drawRect(
      area,
      paint
        ..shader = grain.light
        ..blendMode = BlendMode.plus,
    );
  }

  static const _tileSize = 144;
  static final _sunsetGrain = _noise(27);
  static final _regularGrain = _noise(16);

  static ({ui.ImageShader dark, ui.ImageShader light}) _noise(int amplitude) {
    // Batch equally bright points when building the two repeating textures.
    final groups = List.generate(2 * amplitude + 1, (_) => <double>[]);
    final random = _sequence(0);
    for (var y = .5; y < _tileSize; y++) {
      for (var x = .5; x < _tileSize; x++) {
        final delta = ((random() + random() - 1) * amplitude).round();
        groups[amplitude + delta]
          ..add(x)
          ..add(y);
      }
    }
    ui.ImageShader layer(int sign) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final paint = Paint()
        ..strokeWidth = 1
        ..isAntiAlias = false;
      for (var n = 1; n <= amplitude; n++) {
        final points = Float32List.fromList(groups[amplitude + sign * n]);
        paint.color = Color.fromARGB(255, n, n, n);
        canvas.drawRawPoints(ui.PointMode.points, points, paint);
      }
      final picture = recorder.endRecording();
      final texture = picture.toImageSync(_tileSize, _tileSize);
      picture.dispose();
      final shader = ui.ImageShader(
        texture,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.none,
      );
      texture.dispose();
      return shader;
    }

    return (dark: layer(-1), light: layer(1));
  }
}

const _palettes = [
  [
    Color(0xff0a1449),
    Color(0xff143cae),
    Color(0xff386cff),
    Color(0xff7ddafb),
    Color(0xffffe5d3),
  ],
  [
    Color(0xff241232),
    Color(0xff982244),
    Color(0xfffe5132),
    Color(0xffff993f),
    Color(0xfffff2ae),
  ],
  [
    Color(0xff181829),
    Color(0xff4e5369),
    Color(0xff9eacc6),
    Color(0xffe9e9f6),
    Color(0xfffff8ef),
  ],
  [
    Color(0xff542351),
    Color(0xffad4061),
    Color(0xfff97688),
    Color(0xffffafce),
    Color(0xfffff1c1),
  ],
  [
    Color(0xff06252f),
    Color(0xff0e5458),
    Color(0xff16988c),
    Color(0xff66e1cf),
    Color(0xfff1ffdc),
  ],
  [
    Color(0xff31255a),
    Color(0xff6a499f),
    Color(0xffae89f3),
    Color(0xfff2acc7),
    Color(0xffffde9c),
  ],
  [
    Color(0xff261e1c),
    Color(0xff883122),
    Color(0xfff15826),
    Color(0xffff9a44),
    Color(0xffffeaca),
  ],
  [
    Color(0xff192804),
    Color(0xff446412),
    Color(0xff8ebc1b),
    Color(0xffc6fc32),
    Color(0xfff2ffb6),
  ],
  [
    Color(0xff222244),
    Color(0xff4e3aaf),
    Color(0xff7652e6),
    Color(0xff72c7ff),
    Color(0xfffbf3ff),
  ],
  [
    Color(0xff1e164d),
    Color(0xff394886),
    Color(0xff4882bb),
    Color(0xffff9991),
    Color(0xffffefc9),
  ],
  [
    Color(0xff180d18),
    Color(0xff600f2b),
    Color(0xffe72b42),
    Color(0xffff9576),
    Color(0xffffe7c5),
  ],
  [
    Color(0xff0b283d),
    Color(0xff11448b),
    Color(0xff077fb3),
    Color(0xff49cde0),
    Color(0xffceedfc),
  ],
];
