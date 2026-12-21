import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';

/// One coloured piece of the storage bar.
class BarSeg {
  const BarSeg({required this.id, required this.bytes, required this.color, this.isFree = false});

  final String id;
  final int bytes;
  final Color color;
  final bool isFree;
}

/// The storage bar. It grows from the left, a soft light sweeps across it,
/// and the free space has a slow liquid wave. Tap a piece to lift it.
class StorageBar extends StatefulWidget {
  const StorageBar({
    super.key,
    required this.segments,
    required this.selectedId,
    required this.onSelect,
  });

  final List<BarSeg> segments;
  final String? selectedId;
  final ValueChanged<String?> onSelect;

  @override
  State<StorageBar> createState() => _StorageBarState();
}

class _StorageBarState extends State<StorageBar> with TickerProviderStateMixin {
  late final AnimationController _intro =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));
  late final AnimationController _wave =
  AnimationController(vsync: this, duration: const Duration(seconds: 5));
  bool _started = false;

  String _signature(List<BarSeg> s) => s.map((e) => '${e.id}:${e.bytes}').join('|');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
      _wave.repeat();
    }
  }

  @override
  void didUpdateWidget(StorageBar old) {
    super.didUpdateWidget(old);
    if (_signature(old.segments) != _signature(widget.segments) && !reduceMotion(context)) {
      _intro.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _wave.dispose();
    super.dispose();
  }

  void _tap(Offset p, double width) {
    final total = widget.segments.fold<int>(0, (a, s) => a + s.bytes);
    if (total <= 0) return;
    final widths = _widths(widget.segments, width);
    var x = 0.0;
    for (var i = 0; i < widths.length; i++) {
      if (p.dx >= x && p.dx < x + widths[i]) {
        final s = widget.segments[i];
        if (s.isFree) {
          widget.onSelect(null);
        } else {
          widget.onSelect(widget.selectedId == s.id ? null : s.id);
        }
        return;
      }
      x += widths[i];
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Storage use by type',
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _tap(d.localPosition, box.maxWidth),
          child: SizedBox(
            height: 34,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _wave]),
              builder: (_, _) {
                final t = _intro.value;
                return CustomPaint(
                  painter: _BarPainter(
                    segments: widget.segments,
                    grow: Curves.easeOutCubic.transform(Interval(0, 0.65).transform(t)),
                    sweep: Interval(0.55, 1).transform(t),
                    wave: _wave.value,
                    selectedId: widget.selectedId,
                    track: scheme.surfaceContainerHighest,
                    waveColor: scheme.primary,
                    reduce: reduceMotion(context),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Pixel width of each piece, with a small minimum so thin ones stay visible.
List<double> _widths(List<BarSeg> segs, double width) {
  final total = segs.fold<int>(0, (a, s) => a + s.bytes);
  if (total <= 0 || segs.isEmpty) return List.filled(segs.length, 0);
  final raw = [
    for (final s in segs) s.isFree ? s.bytes / total * width : math.max(s.bytes / total * width, 4.0),
  ];
  final sum = raw.fold<double>(0, (a, b) => a + b);
  return [for (final w in raw) w / sum * width];
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.segments,
    required this.grow,
    required this.sweep,
    required this.wave,
    required this.selectedId,
    required this.track,
    required this.waveColor,
    required this.reduce,
  });

  final List<BarSeg> segments;
  final double grow;
  final double sweep;
  final double wave;
  final String? selectedId;
  final Color track;
  final Color waveColor;
  final bool reduce;

  static const _lift = 5.0;
  static const _gap = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final barTop = _lift;
    final barH = size.height - _lift;
    final widths = _widths(segments, size.width);

    // Empty track behind everything.
    final trackRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, barTop, size.width, barH), const Radius.circular(10));
    canvas.drawRRect(trackRect, Paint()..color = track);

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * grow, size.height));

    var x = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      final w = widths[i];
      final isSel = !s.isFree && s.id == selectedId;
      final dim = selectedId != null && !isSel && !s.isFree;
      final top = isSel ? 0.0 : barTop;
      final rect = Rect.fromLTWH(x + _gap / 2, top, math.max(w - _gap, 1), size.height - top);
      final r = math.min(6.0, rect.width / 2);

      if (s.isFree) {
        _paintFree(canvas, Rect.fromLTWH(x, barTop, w, barH));
      } else {
        final paint = Paint()..color = dim ? s.color.withValues(alpha: 0.35) : s.color;
        canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)), paint);
      }
      x += w;
    }

    // The light sweep that runs across once the bar has grown.
    if (!reduce && sweep > 0 && sweep < 1) {
      const band = 70.0;
      final bx = -band + (size.width + band * 2) * sweep;
      final rect = Rect.fromLTWH(bx, barTop, band, barH);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.45),
            Colors.white.withValues(alpha: 0),
          ]).createShader(rect),
      );
    }
    canvas.restore();
  }

  void _paintFree(Canvas canvas, Rect area) {
    if (area.width < 2) return;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(area, const Radius.circular(6)));
    final path = Path()..moveTo(area.left, area.bottom);
    const steps = 24;
    final base = area.top + area.height * 0.45;
    final amp = reduce ? 0.0 : 2.4;
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final y = base + amp * math.sin(2 * math.pi * (u * 2.2 + wave));
      path.lineTo(area.left + area.width * u, y);
    }
    path
      ..lineTo(area.right, area.bottom)
      ..close();
    canvas.drawPath(path, Paint()..color = waveColor.withValues(alpha: 0.16));

    // A second, slower wave for depth.
    final path2 = Path()..moveTo(area.left, area.bottom);
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final y = base + 3 + amp * math.sin(2 * math.pi * (u * 1.6 - wave * 0.7));
      path2.lineTo(area.left + area.width * u, y);
    }
    path2
      ..lineTo(area.right, area.bottom)
      ..close();
    canvas.drawPath(path2, Paint()..color = waveColor.withValues(alpha: 0.10));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter old) => true;
}
