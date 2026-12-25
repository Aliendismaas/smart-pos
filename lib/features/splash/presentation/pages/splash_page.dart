import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/on_web.dart';
import '../../../onboarding/onboarding.dart';

/// The splash image, full screen, for a moment after the launch screen.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  /// The blue behind the image (and the launch screen before it).
  static const background = Color(0xFF3733CF);

  static const image = AssetImage('assets/images/icon/splash_image.png');

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final _dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _start();
    }
  }

  Future<void> _start() async {
    // Ready before the launch screen goes, so there's no blank flash.
    try {
      await precacheImage(SplashPage.image, context);
    } catch (_) {}
    if (!onComputer) FlutterNativeSplash.remove();
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    context.go(Onboarding.needed ? '/welcome' : '/home');
  }

  @override
  void dispose() {
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SplashPage.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Image(
            image: SplashPage.image,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            semanticLabel: 'Trezora',
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.paddingOf(context).bottom + 48,
            child: _LoadingDots(animation: _dots),
          ),
        ],
      ),
    );
  }
}

/// Three dots that brighten one after another.
class _LoadingDots extends StatelessWidget {
  final Animation<double> animation;

  const _LoadingDots({required this.animation});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(
                  alpha: 0.35 +
                      0.65 * (1 - ((animation.value * 3 - i) % 3).clamp(0, 1)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
