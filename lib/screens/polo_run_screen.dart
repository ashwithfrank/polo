import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/haptics.dart';

/// A tiny hidden game. Tap to jump over the folders. Best score is kept on the
/// phone.
class PoloRunScreen extends StatefulWidget {
  const PoloRunScreen({super.key});

  @override
  State<PoloRunScreen> createState() => _PoloRunScreenState();
}

class _Obstacle {
  _Obstacle(this.x, this.w, this.h);
  double x;
  final double w;
  final double h;
  bool passed = false;
}

class _PoloRunScreenState extends State<PoloRunScreen> with SingleTickerProviderStateMixin {
  static const _bestKey = 'polo_run_best';

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final _rng = math.Random();

  // World, in logical pixels. The ground sits near the bottom.
  static const _ballR = 16.0;
  static const _ballX = 70.0;
  double _w = 360;
  double _h = 480;
  double get _groundY => _h - 90;

  double _y = 0; // height above the ground
  double _vy = 0;
  double _speed = 220;
  double _spawnIn = 1.2;
  double _scrollX = 0;
  final _obstacles = <_Obstacle>[];
  int _score = 0;
  int _best = 0;
  bool _running = false;
  bool _dead = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _best = p.getInt(_bestKey) ?? 0);
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _start() {
    _obstacles.clear();
    _y = 0;
    _vy = 0;
    _speed = 220;
    _spawnIn = 1.0;
    _score = 0;
    _dead = false;
    _running = true;
  }

  void _tap() {
    if (_dead) {
      _start();
      return;
    }
    if (!_running) {
      _start();
    }
    if (_y <= 0.5) {
      _vy = 560;
      Haptics.select();
    }
  }

  void _tick(Duration now) {
    final dt = math.min((now - _last).inMicroseconds / 1e6, 0.05);
    _last = now;
    if (!_running || _dead) {
      // Idle: just let the ground scroll gently.
      _scrollX += 40 * dt;
      setState(() {});
      return;
    }

    _scrollX += _speed * dt;
    _vy -= 1600 * dt;
    _y = math.max(0, _y + _vy * dt);
    if (_y == 0 && _vy < 0) _vy = 0;
    _speed = math.min(520, _speed + 6 * dt);

    _spawnIn -= dt;
    if (_spawnIn <= 0) {
      final tall = 26 + _rng.nextDouble() * 24;
      _obstacles.add(_Obstacle(_w + 20, 26 + _rng.nextDouble() * 14, tall));
      _spawnIn = 0.9 + _rng.nextDouble() * 0.9 + (300 / _speed) * 0.3;
    }

    for (final o in _obstacles) {
      o.x -= _speed * dt;
      if (!o.passed && o.x + o.w < _ballX - _ballR) {
        o.passed = true;
        _score++;
      }
      // Simple box test, a little forgiving.
      final overlapX = _ballX + _ballR - 4 > o.x && _ballX - _ballR + 4 < o.x + o.w;
      final overlapY = _y < o.h - 4;
      if (overlapX && overlapY) _crash();
    }
    _obstacles.removeWhere((o) => o.x + o.w < -20);
    setState(() {});
  }

  Future<void> _crash() async {
    _dead = true;
    Haptics.strong();
    if (_score > _best) {
      _best = _score;
      try {
        final p = await SharedPreferences.getInstance();
        await p.setInt(_bestKey, _best);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Polo Run')),
      body: LayoutBuilder(
        builder: (context, box) {
          _w = box.maxWidth;
          _h = box.maxHeight;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _tap(),
            child: Stack(
              children: [
                CustomPaint(
                  size: Size(_w, _h),
                  painter: _WorldPainter(
                    groundY: _groundY,
                    scrollX: _scrollX,
                    ballX: _ballX,
                    ballR: _ballR,
                    y: _y,
                    obstacles: _obstacles,
                    ground: scheme.outline,
                    ball: scheme.primary,
                    block: scheme.tertiary,
                    sky: scheme.onSurface.withValues(alpha: 0.08),
                    dead: _dead,
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 20,
                  child: Text(
                    '$_score   best $_best',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                if (!_running || _dead)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _dead ? 'Oops!' : 'Polo Run',
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w800, color: scheme.primary),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _dead ? 'Score $_score. Tap to try again' : 'Tap to jump over the folders',
                          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WorldPainter extends CustomPainter {
  _WorldPainter({
    required this.groundY,
    required this.scrollX,
    required this.ballX,
    required this.ballR,
    required this.y,
    required this.obstacles,
    required this.ground,
    required this.ball,
    required this.block,
    required this.sky,
    required this.dead,
  });

  final double groundY;
  final double scrollX;
  final double ballX;
  final double ballR;
  final double y;
  final List<_Obstacle> obstacles;
  final Color ground;
  final Color ball;
  final Color block;
  final Color sky;
  final bool dead;

  @override
  void paint(Canvas canvas, Size size) {
    // Slow clouds.
    final cloud = Paint()..color = sky;
    for (var i = 0; i < 4; i++) {
      final cx = ((i * 190 - scrollX * 0.15) % (size.width + 120)) - 60;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(cx, 70.0 + (i % 2) * 40, 70, 18), const Radius.circular(9)),
        cloud,
      );
    }

    canvas.drawLine(Offset(0, groundY), Offset(size.width, groundY),
        Paint()..color = ground..strokeWidth = 2);
    // Ground ticks that scroll.
    final tick = Paint()..color = ground.withValues(alpha: 0.5)..strokeWidth = 2;
    for (var x = -(scrollX % 40); x < size.width; x += 40) {
      canvas.drawLine(Offset(x, groundY + 10), Offset(x + 12, groundY + 10), tick);
    }

    for (final o in obstacles) {
      final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(o.x, groundY - o.h, o.w, o.h), const Radius.circular(6));
      canvas.drawRRect(r, Paint()..color = block);
      // A little folder tab.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(o.x, groundY - o.h - 5, o.w * 0.45, 7), const Radius.circular(3)),
        Paint()..color = block,
      );
    }

    final center = Offset(ballX, groundY - y - ballR);
    // Shadow shrinks as the ball rises.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(ballX, groundY + 3), width: ballR * 2 * (1 - y / 400).clamp(0.4, 1), height: 6),
      Paint()..color = Colors.black.withValues(alpha: 0.15),
    );
    canvas.drawCircle(center, ballR, Paint()..color = dead ? ball.withValues(alpha: 0.5) : ball);
    // Eyes.
    final eye = Paint()..color = Colors.white;
    canvas.drawCircle(center + const Offset(5, -4), 3.2, eye);
    canvas.drawCircle(center + const Offset(-3, -4), 3.2, eye);
    canvas.drawCircle(center + const Offset(6, -4), 1.5, Paint()..color = Colors.black87);
    canvas.drawCircle(center + const Offset(-2, -4), 1.5, Paint()..color = Colors.black87);
  }

  @override
  bool shouldRepaint(_WorldPainter old) => true;
}
