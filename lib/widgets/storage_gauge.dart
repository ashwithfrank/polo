import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'motion.dart';
import 'storage_bar.dart' show BarSeg;

/// The storage dial: a half circle split into coloured arcs, with a needle.
///
/// The arcs fill while the scan runs, the needle follows them, then swings a
/// little past and settles on the used space. Tap an arc to lift it. The piece
/// called 'system' is drawn hatched, because Polo can't see inside it.
class StorageGauge extends StatefulWidget {
  const StorageGauge({
    super.key,
    required this.segments,
    required this.selectedId,
    required this.onSelect,
    required this.scanning,
    required this.center,
  });

  final List<BarSeg> segments;
  final String? selectedId;
  final ValueChanged<String?> onSelect;

  /// True while the scan is still running. When it turns false the needle settles.
  final bool scanning;

  /// Shown inside the dial, at the bottom.
  final Widget center;

  @override
  State<StorageGauge> createState() => _StorageGaugeState();
}

class _StorageGaugeState extends State<StorageGauge> with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final AnimationController _settle =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  late final AnimationController _glow =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  /// The bytes currently drawn for each piece. They ease towards the real values.
  final Map<String, double> _shown = {};
  Duration _last = Duration.zero;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _follow();
    if (!widget.scanning && !reduceMotion(context)) _settle.forward(from: 0);
  }

  @override
  void didUpdateWidget(StorageGauge old) {
    super.didUpdateWidget(old);
    _follow();
    if (old.scanning && !widget.scanning && !reduceMotion(context)) {
      _settle.forward(from: 0);
    }
    if (old.selectedId != widget.selectedId) _glow.forward(from: 0);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _settle.dispose();
    _glow.dispose();
    super.dispose();
  }

  Map<String, double> get _targets => {for (final s in widget.segments) s.id: s.bytes.toDouble()};

  void _follow() {
    final t = _targets;
    _shown.removeWhere((id, _) => !t.containsKey(id));
    if (reduceMotion(context)) {
      _shown
        ..clear()
        ..addAll(t);
      return;
    }
    for (final id in t.keys) {
      _shown.putIfAbsent(id, () => 0);
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero ? 0.016 : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final t = _targets;
    final total = t.values.fold<double>(0, (a, b) => a + b);
    final close = math.max(total / 2000, 1.0);
    final k = 1 - math.exp(-dt * 5);
    var moving = false;
    for (final id in t.keys) {
      final from = _shown[id] ?? 0;
      final diff = t[id]! - from;
      if (diff.abs() <= close) {
        _shown[id] = t[id]!;
      } else {
        _shown[id] = from + diff * k;
        moving = true;
      }
    }
    setState(() {});
    if (!moving) _ticker.stop();
  }

  void _tap(Offset p, Size size) {
    final g = _Geometry(size);
    final d = p - g.center;
    final dist = d.distance;
    if (d.dy > 6 || dist < g.radius - g.stroke / 2 - 16 || dist > g.radius + g.stroke / 2 + 16) {
      widget.onSelect(null);
      return;
    }
    var angle = math.atan2(d.dy, d.dx);
    if (angle > 0) angle -= 2 * math.pi;
    final fraction = (angle + math.pi) / math.pi;
    if (fraction < 0 || fraction > 1) {
      widget.onSelect(null);
      return;
    }
    final target = _targets.values.fold<double>(0, (a, b) => a + b);
    if (target <= 0) return;
    var from = 0.0;
    for (final s in widget.segments) {
      final share = (_shown[s.id] ?? 0) / target;
      if (fraction >= from && fraction < from + share) {
        if (s.isFree) {
          widget.onSelect(null);
        } else {
          widget.onSelect(widget.selectedId == s.id ? null : s.id);
        }
        return;
      }
      from += share;
    }
    widget.onSelect(null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Storage use by type',
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, box.maxWidth * 0.58);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _tap(d.localPosition, size),
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_settle, _glow]),
                      builder: (_, _) => CustomPaint(
                        painter: _GaugePainter(
                          segments: widget.segments,
                          shown: Map.of(_shown),
                          target: _targets.values.fold<double>(0, (a, b) => a + b),
                          selectedId: widget.selectedId,
                          glow: Curves.easeOut.transform(_glow.value),
                          wobble: _settle.isAnimating
                              ? 0.05 * math.exp(-5 * _settle.value) * math.sin(_settle.value * math.pi * 5)
                              : 0,
                          track: scheme.surfaceContainerHighest,
                          ink: scheme.onSurface,
                          accent: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                  Positioned(left: 0, right: 0, bottom: 4, child: Center(child: widget.center)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Geometry {
  _Geometry(Size size)
      : stroke = 24,
        center = Offset(size.width / 2, size.height - 8) {
    radius = math.min(size.width / 2 - 12 - stroke / 2 - 8, size.height - 20 - stroke / 2);
  }

  final double stroke;
  final Offset center;
  late final double radius;
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.segments,
    required this.shown,
    required this.target,
    required this.selectedId,
    required this.glow,
    required this.wobble,
    required this.track,
    required this.ink,
    required this.accent,
  });

  final List<BarSeg> segments;
  final Map<String, double> shown;
  final double target;
  final String? selectedId;
  final double glow;
  final double wobble;
  final Color track;
  final Color ink;
  final Color accent;

  static const _gap = 0.012;

  Offset _dir(double angle) => Offset(math.cos(angle), math.sin(angle));

  @override
  void paint(Canvas canvas, Size size) {
    final g = _Geometry(size);
    final rect = Rect.fromCircle(center: g.center, radius: g.radius);

    // Empty dial behind everything.
    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = g.stroke
        ..color = track,
    );

    final scale = target <= 0 ? 0.0 : math.pi / target;
    var angle = math.pi;
    var usedAngle = 0.0;

    for (final s in segments) {
      final sweep = (shown[s.id] ?? 0) * scale;
      if (sweep <= 0.0005) continue;
      final from = angle;
      angle += sweep;
      if (!s.isFree) usedAngle += sweep;

      final drawSweep = math.max(sweep - _gap, 0.002);
      final isSel = !s.isFree && s.id == selectedId;
      final dim = selectedId != null && !isSel && !s.isFree;
      final width = g.stroke + (isSel ? 8 * glow : 0);

      if (isSel) {
        canvas.drawArc(
          rect,
          from + _gap / 2,
          drawSweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width + 6
            ..color = s.color.withValues(alpha: 0.35 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }

      if (s.id == 'system') {
        _hatched(canvas, rect, g, from + _gap / 2, drawSweep, s.color, dim);
      } else {
        canvas.drawArc(
          rect,
          from + _gap / 2,
          drawSweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = s.isFree
                ? s.color
                : (dim ? s.color.withValues(alpha: 0.35) : s.color),
        );
      }
    }

    _ticks(canvas, g, math.pi + usedAngle + wobble * math.pi);

    // The needle.
    final needle = math.pi + usedAngle + wobble * math.pi;
    final tip = g.center + _dir(needle) * (g.radius - g.stroke / 2 - 4);
    final base = g.center + _dir(needle + math.pi) * 6;
    canvas.drawLine(
      base,
      tip,
      Paint()
        ..color = ink.withValues(alpha: 0.85)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(g.center, 8, Paint()..color = accent);
    canvas.drawCircle(g.center, 3, Paint()..color = Colors.white.withValues(alpha: 0.9));
  }

  void _hatched(Canvas canvas, Rect rect, _Geometry g, double from, double sweep, Color color,
      bool dim) {
    canvas.drawArc(
      rect,
      from,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = g.stroke
        ..color = color.withValues(alpha: dim ? 0.06 : 0.14),
    );
    final line = Paint()
      ..color = color.withValues(alpha: dim ? 0.2 : 0.65)
      ..strokeWidth = 1.6;
    final inner = g.radius - g.stroke / 2;
    final outer = g.radius + g.stroke / 2;
    // Stripes are slanted: the outer end sits a little further round than the inner end.
    for (var a = from + 0.01; a < from + sweep - 0.02; a += 0.032) {
      final b = math.min(a + 0.03, from + sweep);
      canvas.drawLine(g.center + _dir(a) * inner, g.center + _dir(b) * outer, line);
    }
  }

  void _ticks(Canvas canvas, _Geometry g, double needle) {
    const count = 40;
    final outer = g.radius - g.stroke / 2 - 6;
    for (var i = 0; i <= count; i++) {
      final a = math.pi + i / count * math.pi;
      final major = i % 5 == 0;
      final len = major ? 9.0 : 5.0;
      final lit = a <= needle;
      canvas.drawLine(
        g.center + _dir(a) * outer,
        g.center + _dir(a) * (outer - len),
        Paint()
          ..color = ink.withValues(alpha: lit ? 0.6 : 0.22)
          ..strokeWidth = major ? 2 : 1.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) => true;
}
