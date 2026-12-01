import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/web_loader.dart';

/// Animated launch splash screen with gradient background, 3-layer logo
/// assembly, rotating gold star ring, title, growing gold underline, and tagline.
/// Total timeline is 5.0s; on web cold start it resumes from the HTML loader's
/// elapsed time so there is no restart or jump.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.onFinished});

  /// Called when the 5.0s splash timeline completes.
  final VoidCallback? onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  static const int _totalMs = 5000;

  late final AnimationController _ctrl;
  late final Animation<double> _cProgress;
  late final Animation<double> _peopleProgress;
  late final Animation<double> _leafProgress;
  late final Animation<double> _ringFade;
  late final Animation<double> _ringRotate;
  late final Animation<double> _titleFade;
  late final Animation<double> _underlineWidth;
  late final Animation<double> _taglineFade;
  late final Animation<double> _exitTravel;
  bool _navigated = false;
  bool _preloaded = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    );

    _cProgress = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 0.22, curve: Curves.easeOutCubic),
    );
    _peopleProgress = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.04, 0.26, curve: Curves.easeOutBack),
    );
    _leafProgress = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.07, 0.29, curve: Curves.easeOutCubic),
    );
    _ringFade = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 0.22, curve: Curves.easeOut),
    );
    _ringRotate = Tween<double>(begin: -0.38, end: 0.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.0, 0.48, curve: Curves.easeOutCubic),
      ),
    );
    _titleFade = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.18, 0.34, curve: Curves.easeOut),
    );
    _underlineWidth = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.24, 0.38, curve: Curves.easeOutCubic),
    );
    _taglineFade = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.29, 0.44, curve: Curves.easeOut),
    );
    _exitTravel = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.88, 1.0, curve: Curves.easeInOutCubic),
    );

    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_navigated) {
        _navigated = true;
        if (mounted) widget.onFinished?.call();
      }
    });

    final elapsedMs = kIsWeb ? getWebLoaderElapsedMs() : 0;
    final startFraction = (elapsedMs / _totalMs).clamp(0.0, 0.85);
    _ctrl.forward(from: startFraction);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_preloaded) return;
    _preloaded = true;
    // Preload logo layers in parallel without blocking the first frame.
    for (final path in const [
      'assets/images/logo_layers/logo_c.png',
      'assets/images/logo_layers/logo_people.png',
      'assets/images/logo_layers/logo_leaf.png',
      'assets/images/app_logo.png',
    ]) {
      precacheImage(AssetImage(path), context).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = kIsWeb || MediaQuery.sizeOf(context).width >= 600;
    final logoSize = wide ? 220.0 : 180.0;
    final ringSize = logoSize * 1.32;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0A3A8C), Color(0xFF1160C4)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) {
                  final exit = _exitTravel.value;
                  final travelDy = -36.0 * exit;
                  final travelScale = 1.0 - (0.08 * exit);
                  final travelOpacity = (1.0 - exit).clamp(0.0, 1.0);

                  return Opacity(
                    opacity: travelOpacity,
                    child: Transform.translate(
                      offset: Offset(0, travelDy),
                      child: Transform.scale(
                        scale: travelScale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: ringSize,
                              height: ringSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Opacity(
                                    opacity: _ringFade.value,
                                    child: Transform.rotate(
                                      angle: _ringRotate.value,
                                      child: CustomPaint(
                                        size: Size(ringSize, ringSize),
                                        painter: _SplashStarRingPainter(),
                                      ),
                                    ),
                                  ),
                                  _AnimatedLayer(
                                    progress: _cProgress.value,
                                    offset: Offset(-42 * (1 - _cProgress.value), 0),
                                    scale: 0.7 + 0.3 * _cProgress.value,
                                    angle: -0.14 * (1 - _cProgress.value),
                                    size: logoSize,
                                    asset: 'assets/images/logo_layers/logo_c.png',
                                  ),
                                  _AnimatedLayer(
                                    progress: _peopleProgress.value,
                                    offset: Offset.zero,
                                    scale: 0.5 + 0.5 * _peopleProgress.value,
                                    angle: 0,
                                    size: logoSize,
                                    asset: 'assets/images/logo_layers/logo_people.png',
                                  ),
                                  _AnimatedLayer(
                                    progress: _leafProgress.value,
                                    offset: Offset(
                                      32 * (1 - _leafProgress.value),
                                      28 * (1 - _leafProgress.value),
                                    ),
                                    scale: 0.65 + 0.35 * _leafProgress.value,
                                    angle: 0,
                                    size: logoSize,
                                    asset: 'assets/images/logo_layers/logo_leaf.png',
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            FadeTransition(
                              opacity: _titleFade,
                              child: const Text(
                                'Cabadbaran CitizenSense',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: 110,
                              height: 3.5,
                              child: Center(
                                child: FractionallySizedBox(
                                  widthFactor: _underlineWidth.value.clamp(0.0, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF5B82E),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FadeTransition(
                              opacity: _taglineFade,
                              child: const Text(
                                'City Government of Cabadbaran',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedLayer extends StatelessWidget {
  const _AnimatedLayer({
    required this.progress,
    required this.offset,
    required this.scale,
    required this.angle,
    required this.size,
    required this.asset,
  });

  final double progress;
  final Offset offset;
  final double scale;
  final double angle;
  final double size;
  final String asset;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: progress.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: offset,
        child: Transform.rotate(
          angle: angle,
          child: Transform.scale(
            scale: scale,
            child: Image.asset(
              asset,
              width: size,
              height: size,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashStarRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final radius = size.width / 2 - 10;
    const count = 24;
    final paint = Paint()..color = const Color(0xFFF5B82E).withValues(alpha: 0.72);
    for (var i = 0; i < count; i++) {
      final a = 2 * math.pi * i / count;
      final p = Offset(c.dx + radius * math.cos(a), c.dy + radius * math.sin(a));
      canvas.drawPath(_star(p, 5.5), paint);
    }
  }

  Path _star(Offset c, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rad = i.isEven ? r : r * 0.42;
      final a = -math.pi / 2 + i * math.pi / 5;
      final x = c.dx + rad * math.cos(a);
      final y = c.dy + rad * math.sin(a);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
