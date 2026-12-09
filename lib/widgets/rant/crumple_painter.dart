// The let-go paper crumple. Artwork, licensed like Nib and the mood
// backgrounds under CC BY-NC-SA 4.0, not the GPL: no commercial use. See
// NOTICE.md.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/rendering.dart';

/// How long the page takes to crumple into a ball.
const Duration crumpleDuration = Duration(milliseconds: 1750);

/// How long the ball takes to arc off screen.
const Duration tossDuration = Duration(milliseconds: 600);

/// Share of [CrumplePainter.progress] spent crumpling; the rest is the toss.
final double crumpleShare =
    crumpleDuration.inMilliseconds /
    (crumpleDuration + tossDuration).inMilliseconds;

/// Radius of the finished paper ball (about a 72 px ball).
const double _ballRadius = 38;

/// Same thin line as the mood background doodles.
const double _strokeWidth = 1.2;

/// Speeds up like a throw, then keeps going rather than snapping away.
const Cubic _throw = Cubic(0.45, 0, 0.8, 0.6);

/// Light comes from the top left, a little in front of the page (a unit
/// vector; +z points out of the screen).
const double _lightX = -0.4, _lightY = -0.6, _lightZ = 0.6928;

/// One crumple, seeded so the same [seed] always folds the same way.
///
/// The edges gather and bunch in first while the middle stays flat; one side
/// goes before the other; then it all balls up, lumpy, and settles.
class CrumpleShape {
  CrumpleShape({int? seed, this.content})
    : seed = seed ?? math.Random().nextInt(1 << 30);

  final int seed;

  /// Where the writing is on the page, in its logical pixels. It folds
  /// last, so the words are seen to crumple. Unknown: the top third.
  Rect? content;

  _Mesh? _mesh;

  _Mesh _meshFor(Size size) {
    final mesh = _mesh;
    if (mesh != null && mesh.size == size && mesh.content == content) {
      return mesh;
    }
    mesh?.dispose();
    return _mesh = _Mesh(size, seed, content);
  }

  /// Where the ball forms for a page of [size] (a little off centre).
  Offset ballCentre(Size size) => _meshFor(size).ball;

  void dispose() {
    _mesh?.dispose();
    _mesh = null;
  }
}

/// Draws the page crumpling into a ball, the ball settling, then arcing up
/// and off the right edge with a spin. [progress] runs 0..1 over all of it;
/// [crumpleShare] of it is the crumple.
class CrumplePainter extends CustomPainter {
  CrumplePainter({
    required this.progress,
    required this.shape,
    required this.page,
    required this.paper,
    required this.ink,
  }) : super(repaint: progress);

  /// The page snapshot as a shader in logical pixels, for [page].
  static ImageShader pageShader(ui.Image image, double pixelRatio) =>
      ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Float64List.fromList([
          1 / pixelRatio, 0, 0, 0, //
          0, 1 / pixelRatio, 0, 0, //
          0, 0, 1, 0, //
          0, 0, 0, 1, //
        ]),
        filterQuality: FilterQuality.medium,
      );

  final Animation<double> progress;
  final CrumpleShape shape;

  /// The page snapshot; without one the sheet is plain [paper].
  final Shader? page;
  final Color paper;

  /// Fold and edge lines.
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final mesh = shape._meshFor(size);
    final t = progress.value;
    final c = (t / crumpleShare).clamp(0.0, 1.0);
    final toss = ((t - crumpleShare) / (1 - crumpleShare)).clamp(0.0, 1.0);
    final ball = mesh.ball;

    canvas.save();
    if (toss > 0) {
      // A quick dip to wind up, then up and away off the right edge.
      const windUp = 0.14;
      final s = toss < windUp
          ? -0.06 * math.sin(math.pi * toss / windUp)
          : _throw.transform((toss - windUp) / (1 - windUp));
      final control = Offset(size.width * 0.74, size.height * 0.04);
      final end = Offset(size.width + _ballRadius * 3, size.height * 0.22);
      final m = 1 - s;
      final at = ball * (m * m) + control * (2 * m * s) + end * (s * s);
      canvas
        ..translate(at.dx, at.dy)
        ..rotate(s * math.pi * 2.3)
        ..scale(1 - 0.3 * math.max(0, s))
        ..translate(-ball.dx, -ball.dy);
    } else if (c > _Mesh.settleFrom) {
      // The ball settles: a small, fading rock and squash.
      final q = (c - _Mesh.settleFrom) / (1 - _Mesh.settleFrom);
      final fade = (1 - q) * (1 - q);
      canvas
        ..translate(ball.dx, ball.dy)
        ..rotate(0.09 * math.sin(q * math.pi * 3) * fade)
        ..scale(
          1 + 0.05 * math.sin(q * math.pi * 2) * fade,
          1 - 0.04 * math.sin(q * math.pi * 2) * fade,
        )
        ..translate(-ball.dx, -ball.dy);
    }
    mesh.paint(canvas, c, page: page, paper: paper, ink: ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CrumplePainter old) =>
      old.page != page ||
      old.shape != shape ||
      old.paper != paper ||
      old.ink != ink;
}

/// The sheet as a grid of points with everything that doesn't change
/// worked out once; each frame only moves the points and refills the
/// vertex buffers.
class _Mesh {
  _Mesh(this.size, int seed, this.content) {
    final r = math.Random(seed);
    final w = size.width, h = size.height;
    final minSide = size.shortestSide;
    _minSide = minSide;
    final page = Offset.zero & size;
    var text = content?.intersect(page) ?? Rect.zero;
    if (text.isEmpty) text = Rect.fromLTWH(0, 0, w, h / 3);

    final early = _Noise(r, 2.2); // which side goes first
    final caves = _Noise(r, 2.6); // which side caves in further
    final lump = _Noise(r, 1.8); // the ball's lumps
    final twist = _Noise(r, 2.2);
    final foldX = _Noise(r, 6), foldY = _Noise(r, 6);
    final ridge = _Noise(r, 5);
    final crinkleX = _Noise(r, 13), crinkleY = _Noise(r, 13);

    cols = 14;
    rows = (cols * h / w).round().clamp(10, 30);
    // The ball forms between the middle and the writing.
    ball =
        Offset.lerp(size.center(Offset.zero), text.center, 0.55)! +
        Offset(
          (r.nextDouble() * 2 - 1) * 0.05 * w,
          (r.nextDouble() * 2 - 1) * 0.03 * h,
        );

    // The blob it gathers into on the way: irregular, leaning one way, and
    // big enough to keep the writing in it while blank paper folds round.
    final blobCentre =
        Offset.lerp(ball, text.center, 0.6)! +
        Offset(
          (r.nextDouble() * 2 - 1) * 0.04 * w,
          (r.nextDouble() * 2 - 1) * 0.03 * h,
        );
    final blobRx = (text.width * 0.55 + 0.04 * w).clamp(0.4 * w, 0.47 * w);
    final blobRy = (text.height * 0.6 + 0.04 * h).clamp(
      math.min(0.42 * h, 0.5 * w),
      math.max(0.47 * h, 0.5 * w),
    );
    final blobPhase1 = r.nextDouble() * 2 * math.pi;
    final blobPhase2 = r.nextDouble() * 2 * math.pi;
    final fade = 0.08 * minSide;

    final n = (cols + 1) * (rows + 1);
    _blobX = Float64List(n);
    _blobY = Float64List(n);
    _restX = Float64List(n);
    _restY = Float64List(n);
    _ballX = Float64List(n);
    _ballY = Float64List(n);
    _start1 = Float64List(n);
    _start2 = Float64List(n);
    _foldX = Float64List(n);
    _foldY = Float64List(n);
    _height = Float64List(n);
    _edge = Float64List(n);
    _bowl = Float64List(n);
    _ballShadow = Float64List(n);
    _rolled = Float64List(n);
    _inked = Uint8List(n);
    _x = Float64List(n);
    _y = Float64List(n);
    _z = Float64List(n);
    _done = Float64List(n);
    _text = Float64List(n);
    _shade = Float64List(n);
    _shareOf = Float64List(n);
    _pointColors = Int32List(n);

    for (var j = 0; j <= rows; j++) {
      for (var i = 0; i <= cols; i++) {
        final k = j * (cols + 1) + i;
        final u = i / cols, v = j / rows;
        final x = u * w, y = v * h;
        _restX[k] = x;
        _restY[k] = y;

        // 1 on the writing, fading to 0 just outside it.
        final ox = math.max(0.0, math.max(text.left - x, x - text.right));
        final oy = math.max(0.0, math.max(text.top - y, y - text.bottom));
        final inText = (1 - math.sqrt(ox * ox + oy * oy) / fade).clamp(
          0.0,
          1.0,
        );
        _text[k] = inText;

        // 1 on the border, 0 from a little way in.
        final fromEdge = math.min(math.min(x, w - x), math.min(y, h - y));
        final border = (1 - fromEdge / (minSide * 0.2)).clamp(0.0, 1.0);

        // Into a lumpy, twisted ball: the square maps onto a disk, so the
        // border ends up round the outside.
        final sx = 2 * u - 1, sy = 2 * v - 1;
        final dx = sx * math.sqrt(1 - sy * sy / 2);
        final dy = sy * math.sqrt(1 - sx * sx / 2);
        final turn = 0.9 * twist(u, v) + 0.5 * (r.nextDouble() - 0.5);
        final radius =
            _ballRadius *
            (0.8 + 0.24 * r.nextDouble()) *
            (1 + 0.16 * lump(u, v));
        final cos = math.cos(turn), sin = math.sin(turn);
        _ballX[k] = ball.dx + (dx * cos - dy * sin) * radius;
        _ballY[k] = ball.dy + (dx * sin + dy * cos) * radius;

        // Gathering: whatever lies outside a lumpy blob folds back over
        // the middle, which stays flat and readable. One side goes first
        // and caves in further.
        final ahead = (early(u, v) + 1) / 2;
        final cave = (caves(u, v) + 1) / 2;
        final rx = x - blobCentre.dx, ry = y - blobCentre.dy;
        final dist = math.sqrt(rx * rx + ry * ry);
        final angle = math.atan2(ry, rx);
        final ca = math.cos(angle) / blobRx, sa = math.sin(angle) / blobRy;
        final rim =
            (1 / math.sqrt(ca * ca + sa * sa)) *
            (0.95 +
                0.12 * math.sin(angle * 2 + blobPhase1) +
                0.08 * math.sin(angle * 3 + blobPhase2) -
                0.22 * cave);
        // The writing never folds under in this stage.
        final over = math.max(0.0, dist - rim) * (1 - inText);
        // Folded back: the further out, the further in it lands, easing
        // off so the far edge doesn't bunch into spikes.
        final to = over > 0
            ? rim *
                  (1 -
                      (0.6 + 0.15 * cave) * (1 - math.exp(-over / (rim * 0.7))))
            : dist * 0.97;
        final scale = dist == 0 ? 0.0 : to / dist;
        _blobX[k] = blobCentre.dx + rx * scale;
        _blobY[k] = blobCentre.dy + ry * scale;
        final outside = (over / (minSide * 0.35)).clamp(0.0, 1.0);
        final edge = math.max(outside, 0.6 * border) * (1 - inText);
        _edge[k] = edge;
        // No per-point jitter: points travel far, so any would tear the
        // edge into spikes.
        _start1[k] = 0.08 * (1 - edge) + 0.14 * ahead + 0.06 * inText;
        // Balling up, the same side first, the writing last.
        _start2[k] = 0.4 + 0.08 * ahead + 0.12 * inText;

        // Broad folds plus finer crinkles, both smooth so nothing tears.
        _foldX[k] =
            0.7 * foldX(u, v) +
            0.3 * crinkleX(u, v) +
            0.05 * (r.nextDouble() * 2 - 1);
        _foldY[k] =
            0.7 * foldY(u, v) +
            0.3 * crinkleY(u, v) +
            0.05 * (r.nextDouble() * 2 - 1);
        // Ridged noise gives sharp creases; the random part, small facets.
        _height[k] =
            0.55 * (1 - 2 * ridge(u, v).abs()) +
            0.45 * (r.nextDouble() * 2 - 1);
        _bowl[k] = 1 - (sx * sx + sy * sy) / 2;
        // On the ball, the side away from the light sits in soft shadow.
        final bx = (_ballX[k] - ball.dx) / _ballRadius;
        final by = (_ballY[k] - ball.dy) / _ballRadius;
        _ballShadow[k] = (0.55 * bx + 0.65 * by).clamp(-1.0, 1.0);
        // Only some fold lines are drawn, so it stays light.
        _inked[k] = r.nextDouble() < 0.4 ? 1 : 0;
      }
    }

    // Two triangles a cell, diagonals alternating so folds don't all lean
    // one way. Drawn middle first, border last, so the edges fold over it.
    final tris = <(int, int, int, double)>[];
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final a = j * (cols + 1) + i, b = a + 1;
        final c = a + cols + 1, d = c + 1;
        final halves = (i + j).isOdd
            ? [(a, b, d), (a, d, c)]
            : [(a, b, c), (b, d, c)];
        for (final (p, q, s) in halves) {
          // The writing goes on top, so it stays in view to the end.
          final layer =
              (_edge[p] + _edge[q] + _edge[s]) / 3 +
              0.3 * r.nextDouble() +
              2 * (_text[p] + _text[q] + _text[s]) / 3;
          tris.add((p, q, s, layer));
        }
      }
    }
    tris.sort((x, y) => x.$4.compareTo(y.$4));

    final count = tris.length;
    _tris = Int32List(count * 3);
    for (var t = 0; t < count; t++) {
      _tris[t * 3] = tris[t].$1;
      _tris[t * 3 + 1] = tris[t].$2;
      _tris[t * 3 + 2] = tris[t].$3;
    }
    _normals = Float64List(count * 3);
    _crumpled = Float64List(count);
    _positions = Float32List(count * 6);
    _colors = Int32List(count * 3);
    _texture = Float32List(count * 6);
    for (var t = 0; t < count * 3; t++) {
      _shareOf[_tris[t]] += 1;
    }
    for (var k = 0; k < n; k++) {
      _shareOf[k] = 1 / _shareOf[k];
    }

    // Pairs of triangles sharing an edge, for drawing the sharper folds.
    final seen = <int, int>{};
    final ridges = <int>[];
    for (var t = 0; t < count; t++) {
      for (var e = 0; e < 3; e++) {
        final p = _tris[t * 3 + e], q = _tris[t * 3 + (e + 1) % 3];
        final int key = p < q ? p * n + q : q * n + p;
        final other = seen.remove(key);
        if (other == null) {
          seen[key] = t;
        } else {
          ridges.addAll([other, t, p, q]);
        }
      }
    }
    _ridges = Int32List.fromList(ridges);

    _rim = Int32List.fromList([
      for (var i = 0; i < cols; i++) i,
      for (var j = 0; j < rows; j++) j * (cols + 1) + cols,
      for (var i = cols; i > 0; i--) rows * (cols + 1) + i,
      for (var j = rows; j > 0; j--) j * (cols + 1),
    ]);
    // Each stretch of the paper's edge belongs to one triangle (the edges
    // left unpaired above): its layer decides what can cover it.
    final rimEdges = <int>[];
    for (var i = 0; i < _rim.length; i++) {
      final p = _rim[i], q = _rim[(i + 1) % _rim.length];
      final t = seen[p < q ? p * n + q : q * n + p];
      if (t != null) rimEdges.addAll([t, p, q]);
    }
    _rimEdges = Int32List.fromList(rimEdges);

    _chunkEnd = Int32List.fromList([
      for (var i = 1; i <= _layers; i++) (count * i / _layers).round(),
    ]);
  }

  /// Triangles are drawn in this many runs, back to front, each with its
  /// own fold and edge lines, so lines under a fold stay hidden by it.
  static const int _layers = 12;

  int _layerOf(int t) {
    var i = 0;
    while (t >= _chunkEnd[i]) {
      i++;
    }
    return i;
  }

  /// When (0..1 of the crumple) the ball has formed and starts to settle.
  static const double settleFrom = 0.91;

  final Size size;
  final Rect? content;
  late final Offset ball;
  late final int cols, rows;
  late final double _minSide;

  // Per point, fixed.
  late final Float64List _restX, _restY, _ballX, _ballY, _blobX, _blobY;
  late final Float64List _start1, _start2, _foldX, _foldY;
  late final Float64List _height, _edge, _bowl, _ballShadow, _rolled;
  late final Uint8List _inked;
  // Per point, this frame.
  late final Float64List _x, _y, _z, _done, _shade;
  // 0..1 how much of the writing each point is on; 1 / its triangles.
  late final Float64List _text, _shareOf;
  late final Int32List _pointColors;
  // Per triangle.
  late final Int32List _tris, _ridges, _rim, _rimEdges, _chunkEnd;
  late final Float64List _normals, _crumpled;
  late final Float32List _positions, _texture;
  late final Int32List _colors;

  double? _builtFor;
  bool? _builtDark;
  final List<ui.Vertices> _vertices = [];
  final Path _rimPath = Path();
  final List<Path> _ridgePaths = [for (var i = 0; i < _layers; i++) Path()];
  final List<Path> _edgePaths = [for (var i = 0; i < _layers; i++) Path()];
  double _ridgeAlpha = 0;

  void dispose() {
    for (final v in _vertices) {
      v.dispose();
    }
    _vertices.clear();
  }

  static double _smooth(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  /// Whether triangle [t] has been turned over (its corners now wind the
  /// other way), showing the back of the paper.
  bool _isBack(int t) {
    final a = _tris[t * 3], b = _tris[t * 3 + 1], d = _tris[t * 3 + 2];
    return (_x[b] - _x[a]) * (_y[d] - _y[a]) -
            (_y[b] - _y[a]) * (_x[d] - _x[a]) <
        0;
  }

  void _build(double c, bool dark) {
    if (_builtFor == c && _builtDark == dark) return;
    _builtFor = c;
    _builtDark = dark;

    final cup =
        0.05 *
        _minSide *
        _smooth((c - 0.12) / 0.4) *
        (1 - _smooth((c - 0.55) / 0.35));
    for (var k = 0; k < _x.length; k++) {
      final g = _smooth((c - _start1[k]) / 0.36);
      final b = _smooth((c - _start2[k]) / 0.3);
      final gather = g;
      final edge = _edge[k];
      final bunching = g * (1 - b) * (0.2 + 0.8 * edge);
      // The writing wrinkles where it lies before it goes.
      final wrinkle = _text[k] * g * (1 - b);
      final amp =
          0.05 * _minSide * bunching +
          0.03 * _minSide * wrinkle +
          0.12 * _ballRadius * b;
      final gx = _restX[k] + (_blobX[k] - _restX[k]) * gather;
      final gy = _restY[k] + (_blobY[k] - _restY[k]) * gather;
      _x[k] = gx + (_ballX[k] - gx) * b + _foldX[k] * amp;
      _y[k] = gy + (_ballY[k] - gy) * b + _foldY[k] * amp;
      final rise =
          0.05 * _minSide * bunching +
          0.04 * _minSide * wrinkle +
          0.32 * _ballRadius * b;
      _z[k] = _height[k] * rise - cup * _bowl[k];
      _done[k] = math.min(1, bunching * 1.4 + b);
      _rolled[k] = b;
    }

    _rimPath
      ..reset()
      ..moveTo(_x[_rim[0]], _y[_rim[0]]);
    for (var i = 1; i < _rim.length; i++) {
      _rimPath.lineTo(_x[_rim[i]], _y[_rim[i]]);
    }
    _rimPath.close();

    // Light each triangle, then share it out to its corners, so shading
    // runs smoothly across the paper instead of in flat facets.
    final count = _crumpled.length;
    _shade.fillRange(0, _shade.length, 0);
    for (var t = 0; t < count; t++) {
      final a = _tris[t * 3], b = _tris[t * 3 + 1], d = _tris[t * 3 + 2];
      final ax = _x[b] - _x[a], ay = _y[b] - _y[a], az = _z[b] - _z[a];
      final bx = _x[d] - _x[a], by = _y[d] - _y[a], bz = _z[d] - _z[a];
      // Flat, every triangle's normal is +z (towards you); a fold that
      // turns one over shows the paper's back.
      var nx = ay * bz - az * by;
      var ny = az * bx - ax * bz;
      var nz = ax * by - ay * bx;
      final len = math.sqrt(nx * nx + ny * ny + nz * nz) * (nz < 0 ? -1 : 1);
      if (len == 0) {
        nx = 0;
        ny = 0;
        nz = 1;
      } else {
        nx /= len;
        ny /= len;
        nz /= len;
      }
      _normals[t * 3] = nx;
      _normals[t * 3 + 1] = ny;
      _normals[t * 3 + 2] = nz;
      _crumpled[t] = (_done[a] + _done[b] + _done[d]) / 3;
      // 0 when flat, above 0 facing the light, below 0 facing away.
      final lit = nx * _lightX + ny * _lightY + nz * _lightZ - _lightZ;
      _shade[a] += lit;
      _shade[b] += lit;
      _shade[d] += lit;
    }

    for (var k = 0; k < _shade.length; k++) {
      final lit = _shade[k] * _shareOf[k] - 0.35 * _rolled[k] * _ballShadow[k];
      final double level;
      if (dark) {
        // Dark paper (screen): ridges facing the light glow a little.
        final x = math.max(0.0, lit);
        level = 0.22 * x / (x + 0.4) + 0.03 * _done[k];
      } else {
        // Light paper (modulate): soft grey in the folds, at most about a
        // fifth darker, most of it barely shaded at all.
        final x = math.max(0.0, -lit);
        level = 1 - 0.3 * x / (x + 0.4) - 0.02 * _done[k];
      }
      final grey = (level.clamp(0.0, 1.0) * 255).round();
      _pointColors[k] = 0xFF000000 | (grey << 16) | (grey << 8) | grey;
    }

    for (var t = 0; t < count; t++) {
      final back = _isBack(t);
      for (var v = 0; v < 3; v++) {
        final p = _tris[t * 3 + v];
        _positions[(t * 3 + v) * 2] = _x[p];
        _positions[(t * 3 + v) * 2 + 1] = _y[p];
        // The back of the paper has no writing: sample one blank point by
        // the page's top-left corner, inside its margin.
        _texture[(t * 3 + v) * 2] = back ? 2 : _restX[p];
        _texture[(t * 3 + v) * 2 + 1] = back ? 2 : _restY[p];
        _colors[t * 3 + v] = _pointColors[p];
      }
    }

    // A few of the sharpest folds get a thin line, fainter once it's a
    // ball; the paper's edge gets one too.
    for (var i = 0; i < _layers; i++) {
      _ridgePaths[i].reset();
      _edgePaths[i].reset();
    }
    for (var i = 0; i < _rimEdges.length; i += 3) {
      final p = _rimEdges[i + 1], q = _rimEdges[i + 2];
      _edgePaths[_layerOf(_rimEdges[i])]
        ..moveTo(_x[p], _y[p])
        ..lineTo(_x[q], _y[q]);
    }
    _ridgeAlpha =
        0.35 *
        _smooth((c - 0.06) / 0.2) *
        (1 - 0.75 * _smooth((c - 0.5) / 0.35));
    if (_ridgeAlpha > 0) {
      for (var i = 0; i < _ridges.length; i += 4) {
        final t1 = _ridges[i], t2 = _ridges[i + 1];
        if (_crumpled[t1] < 0.25 || _crumpled[t2] < 0.25) continue;
        final cos =
            _normals[t1 * 3] * _normals[t2 * 3] +
            _normals[t1 * 3 + 1] * _normals[t2 * 3 + 1] +
            _normals[t1 * 3 + 2] * _normals[t2 * 3 + 2];
        if (cos > 0.15) continue;
        final p = _ridges[i + 2], q = _ridges[i + 3];
        if (_inked[p] == 0 || _inked[q] == 0) continue;
        _ridgePaths[math.max(_layerOf(t1), _layerOf(t2))]
          ..moveTo(_x[p], _y[p])
          ..lineTo(_x[q], _y[q]);
      }
    }

    dispose();
    var from = 0;
    for (final end in _chunkEnd) {
      _vertices.add(
        ui.Vertices.raw(
          VertexMode.triangles,
          Float32List.sublistView(_positions, from * 6, end * 6),
          textureCoordinates: Float32List.sublistView(
            _texture,
            from * 6,
            end * 6,
          ),
          colors: Int32List.sublistView(_colors, from * 3, end * 3),
        ),
      );
      from = end;
    }
  }

  void paint(
    Canvas canvas,
    double c, {
    required Shader? page,
    required Color paper,
    required Color ink,
  }) {
    final dark = paper.computeLuminance() < 0.2;
    _build(c, dark);

    final lift = math.min(1.0, c * 5);
    if (lift > 0) {
      canvas.drawPath(
        _rimPath.shift(Offset(0, 2 + 3 * lift)),
        Paint()
          ..color = const Color(0xFF000000).withValues(alpha: 0.2 * lift)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 6 * lift),
      );
    }

    final sheet = Paint()
      ..color = paper
      ..shader = page;
    final blend = dark ? BlendMode.screen : BlendMode.modulate;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final ridgeInk = ink.withValues(alpha: ink.a * _ridgeAlpha);
    final edgeInk = ink.withValues(
      alpha: ink.a * 0.7 * lift * (1 - 0.8 * _smooth((c - 0.5) / 0.3)),
    );
    for (var i = 0; i < _layers; i++) {
      canvas.drawVertices(_vertices[i], blend, sheet);
      if (_ridgeAlpha > 0) {
        canvas.drawPath(_ridgePaths[i], line..color = ridgeInk);
      }
      if (lift > 0) canvas.drawPath(_edgePaths[i], line..color = edgeInk);
    }
  }
}

/// A smooth wobbly field in -1..1 over the unit square.
class _Noise {
  _Noise(math.Random r, double frequency)
    : _terms = [
        for (var i = 0; i < 3; i++)
          (
            fu: (r.nextDouble() * 2 - 1) * frequency * (1 + i * 0.8),
            fv: (r.nextDouble() * 2 - 1) * frequency * (1 + i * 0.8),
            phase: r.nextDouble() * 2 * math.pi,
            amp: const [1.0, 0.6, 0.35][i],
          ),
      ];

  final List<({double fu, double fv, double phase, double amp})> _terms;

  double call(double u, double v) {
    var sum = 0.0;
    for (final t in _terms) {
      sum += t.amp * math.sin(t.fu * u + t.fv * v + t.phase);
    }
    return sum / 1.95;
  }
}
