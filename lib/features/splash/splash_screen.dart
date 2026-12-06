import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../main/main_navigation_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );

    _scaleAnimation = Tween<double>(begin: 0.82, end: 1.05).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.7, curve: Curves.easeOutCubic),
      ),
    );

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.4, curve: Curves.easeIn),
      ),
    );

    _controller.forward();
    _navigateToHome();
  }

  Future<void> _navigateToHome() async {
    await Future<void>.delayed(const Duration(milliseconds: 2800));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (_, __, ___) => const MainNavigationScreen(),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 1.04, end: 1.0).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C0C0E),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final progress = _controller.value;
          final angle = progress * 2 * math.pi;

          return Stack(
            alignment: Alignment.center,
            children: [
              // Light Aura Sweeping behind the glass N logo
              CustomPaint(
                painter: _GlassGlowPainter(angle: angle, progress: progress),
                size: const Size(280, 280),
              ),

              // Animated Glass N Logo
              Opacity(
                opacity: _opacityAnimation.value,
                child: Transform.scale(
                  scale: _scaleAnimation.value,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(38),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFFA233B).withValues(alpha: 0.25 * progress),
                          blurRadius: 40,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 170,
                      height: 170,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GlassGlowPainter extends CustomPainter {
  _GlassGlowPainter({required this.angle, required this.progress});

  final double angle;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Orbiting light beam 1
    final light1 = Offset(
      center.dx + math.cos(angle) * (radius * 0.55),
      center.dy + math.sin(angle) * (radius * 0.55),
    );

    final paint1 = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFA233B).withValues(alpha: 0.5 * progress),
          const Color(0xFF7C4DFF).withValues(alpha: 0.25 * progress),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: light1, radius: 110));

    canvas.drawCircle(light1, 110, paint1);

    // Orbiting light beam 2
    final light2 = Offset(
      center.dx + math.cos(-angle + math.pi) * (radius * 0.45),
      center.dy + math.sin(-angle + math.pi) * (radius * 0.45),
    );

    final paint2 = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: 0.35 * progress),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: light2, radius: 90));

    canvas.drawCircle(light2, 90, paint2);
  }

  @override
  bool shouldRepaint(covariant _GlassGlowPainter oldDelegate) {
    return oldDelegate.angle != angle || oldDelegate.progress != progress;
  }
}
