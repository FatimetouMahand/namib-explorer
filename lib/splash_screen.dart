import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const _gold = Color(0xFFF8CB8F);
const _cream = Color(0xFFFFF4E3);
const _blue = Color(0xFFBBE5F5);

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.child});

  final Widget child;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exit;
  Timer? _timer;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _finished = true);
        }
      });

    _timer = Timer(const Duration(seconds: 5), _dismiss);
  }

  void _dismiss() {
    if (!mounted || _finished || _exit.isAnimating) return;
    _timer?.cancel();

    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _finished = true);
      return;
    }

    _exit.forward();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: !_finished,
          child: ExcludeFocus(
            excluding: !_finished,
            child: IgnorePointer(
              ignoring: !_finished,
              child: widget.child,
            ),
          ),
        ),
        if (!_finished)
          AnimatedBuilder(
            animation: _exit,
            child: _OpeningArtwork(onContinue: _dismiss),
            builder: (context, child) {
              final progress = Curves.easeInOutCubic.transform(_exit.value);

              return Opacity(
                opacity: 1 - progress,
                child: Transform.scale(
                  scale: 1 + .035 * progress,
                  child: child,
                ),
              );
            },
          ),
      ],
    );
  }
}

class _OpeningArtwork extends StatelessWidget {
  const _OpeningArtwork({required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 380;

    return Material(
      color: const Color(0xFF203749),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/namib.png',
            fit: BoxFit.cover,
            alignment: const Alignment(.12, .10),
            excludeFromSemantics: true,
            errorBuilder: (context, error, stackTrace) {
              return const CustomPaint(painter: _DesertFallback());
            },
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .48, 1],
                colors: [
                  Color(0x66223548),
                  Color(0x201B3141),
                  Color(0xDD192433),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(34),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 25, 20, 19),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(34),
                          border: Border.all(color: const Color(0x8FFFE0B4)),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0x9734495C),
                              Color(0xA32D2533),
                              Color(0x7548312A),
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _CompassMedallion(),
                            const SizedBox(height: 15),
                            const Text(
                              'DESERT GUARDIAN',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _cream,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2.8,
                              ),
                            ),
                            const SizedBox(height: 11),
                            Semantics(
                              header: true,
                              child: ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback: (bounds) {
                                  return const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: [0, .38, .58, 1],
                                    colors: [
                                      Colors.white,
                                      _cream,
                                      _gold,
                                      _blue,
                                    ],
                                  ).createShader(bounds);
                                },
                                child: Text(
                                  'Commencez\nvotre voyage',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Georgia',
                                    fontFamilyFallback: const [
                                      'Times New Roman',
                                      'serif',
                                    ],
                                    fontStyle: FontStyle.italic,
                                    fontWeight: FontWeight.w600,
                                    fontSize: narrow ? 33 : 42,
                                    height: 1.05,
                                    letterSpacing: -.7,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            OutlinedButton.icon(
                              onPressed: onContinue,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _cream,
                                backgroundColor: const Color(0x3232495D),
                                side: const BorderSide(
                                  color: Color(0x75FFE0B4),
                                ),
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(
                                Icons.map_outlined,
                                color: _blue,
                                size: 17,
                              ),
                              label: const Text('Continuer'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompassMedallion extends StatelessWidget {
  const _CompassMedallion();

  @override
  Widget build(BuildContext context) {
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, .003)
        ..rotateX(-.25)
        ..rotateY(.22),
      child: Container(
        width: 96,
        height: 96,
        padding: const EdgeInsets.all(5),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(
            colors: [
              Color(0xFF694634),
              _gold,
              _cream,
              Color(0xFF9E6247),
              Color(0xFF694634),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0xBF151925),
              blurRadius: 14,
              offset: Offset(0, 7),
            ),
            BoxShadow(color: Color(0x55EFA568), blurRadius: 22),
          ],
        ),
        child: const DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: Alignment(-.35, -.4),
              colors: [Color(0xFF547987), Color(0xFF162B3C)],
            ),
          ),
          child: CustomPaint(painter: _CompassFace()),
        ),
      ),
    );
  }
}

class _CompassFace extends CustomPainter {
  const _CompassFace();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    for (var i = 0; i < 24; i++) {
      final angle = i * math.pi / 12;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final major = i % 6 == 0;
      canvas.drawLine(
        center + direction * (radius - (major ? 11 : 8)),
        center + direction * (radius - 4),
        Paint()
          ..color = major ? _cream : const Color(0x85BBE5F5)
          ..strokeWidth = major ? 1.6 : 1,
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.pi / 5);

    _face(canvas, const Offset(0, -28), const Offset(-8, 0), _cream);
    _face(canvas, const Offset(0, -28), const Offset(8, 0), _gold);
    _face(canvas, const Offset(0, 28), const Offset(-8, 0), _blue);
    _face(
      canvas,
      const Offset(0, 28),
      const Offset(8, 0),
      const Color(0xFF548BAA),
    );

    canvas.drawCircle(Offset.zero, 4, Paint()..color = _cream);
    canvas.restore();
  }

  void _face(Canvas canvas, Offset tip, Offset wing, Color color) {
    final face = ui.Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(wing.dx, wing.dy)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(face, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _CompassFace oldDelegate) => false;
}

class _DesertFallback extends CustomPainter {
  const _DesertFallback();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF294760),
            Color(0xFF9D7780),
            Color(0xFFF6B280),
          ],
        ).createShader(bounds),
    );

    final sun = Offset(w * .76, h * .31);
    final glow = Rect.fromCircle(
      center: sun,
      radius: size.shortestSide * .32,
    );
    canvas.drawOval(
      glow,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFE5AC), Color(0x00FFE5AC)],
        ).createShader(glow),
    );

    const dunes = [
      (.58, Color(0xFFB87858), Color(0xFF684850)),
      (.72, Color(0xFFE4A46E), Color(0xFF775049)),
      (.85, Color(0xFF916044), Color(0xFF392C3E)),
    ];

    for (final (level, light, shadow) in dunes) {
      final path = ui.Path()
        ..moveTo(0, h * level)
        ..cubicTo(
          w * .30, h * (level - .14),
          w * .57, h * (level + .10),
          w, h * (level - .09),
        )
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, shadow],
          ).createShader(bounds),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DesertFallback oldDelegate) => false;
}