import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'field_browser_stub.dart'
    if (dart.library.js_interop) 'field_browser.dart' as browser;

class FieldCompass extends StatefulWidget {
  const FieldCompass({super.key});

  @override
  State<FieldCompass> createState() => _FieldCompassState();
}

class _FieldCompassState extends State<FieldCompass> {
  StreamSubscription<double>? _subscription;
  Timer? _timeout;
  double? _heading;
  double _turns = 0;
  bool _starting = false;

  Future<void> _start() async {
    if (_starting || _subscription != null) return;
    setState(() => _starting = true);
    try {
      await browser.enableCompass();
      if (!mounted) return;
      _subscription = browser.headings.listen(_update);
      _timeout = Timer(const Duration(seconds: 8), () {
        if (_heading == null) _unavailable();
      });
    } catch (_) {
      if (mounted) _unavailable();
    }
  }

  void _update(double heading) {
    if (_heading != null && (heading - _heading!).abs() < 1) return;
    _timeout?.cancel();
    final target = -heading / 360;
    final shortest = (target - _turns + .5) % 1 - .5;
    setState(() {
      _heading = heading;
      _turns += shortest;
      _starting = false;
    });
  }

  void _unavailable() {
    _subscription?.cancel();
    _subscription = null;
    setState(() => _starting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Cap indisponible. Vérifie les autorisations et le capteur.')),
    );
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = _heading == null
        ? (_starting ? 'Recherche du cap…' : 'Activer la boussole')
        : 'Cap : ${_heading!.round() % 360}°';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: _start,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .004)
                  ..rotateX(-.30)
                  ..rotateY(.17),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFD393), Color(0xFF72503C), Color(0xFFC29468)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: const Color(0xFFFFD3A3)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, offset: Offset(0, 4), blurRadius: 5),
                    ],
                  ),
                  padding: const EdgeInsets.all(3),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [Color(0xFF496176), Color(0xFF13222F)],
                      ),
                    ),
                    child: AnimatedRotation(
                      turns: _turns,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: CustomPaint(painter: _Needle(active: _heading != null)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Needle extends CustomPainter {
  const _Needle({required this.active});
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final tick = Paint()..color = const Color(0x80FFFFFF)..strokeWidth = 1;
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(center + direction * (radius - 4),
          center + direction * (radius - 1), tick);
    }

    for (final north in [true, false]) {
      final point = center.translate(0, north ? -radius + 5 : radius - 5);
      final shape = Path()
        ..moveTo(point.dx, point.dy)
        ..lineTo(center.dx + 3.5, center.dy)
        ..lineTo(center.dx - 3.5, center.dy)
        ..close();
      final shades = north
          ? (active ? const [Color(0xFFFFE0A8), Color(0xFFB26C40)]
                    : const [Color(0xFFCFCCC5), Color(0xFF696E72)])
          : const [Color(0xFFD4E6F2), Color(0xFF5B778C)];
      canvas.drawPath(shape, Paint()..shader = LinearGradient(colors: shades)
          .createShader(Rect.fromCenter(center: center, width: 7, height: 20)));
    }
    canvas.drawCircle(center, 2, Paint()..color = const Color(0xFFFFF4DD));
  }

  @override
  bool shouldRepaint(_Needle oldDelegate) => active != oldDelegate.active;
}
