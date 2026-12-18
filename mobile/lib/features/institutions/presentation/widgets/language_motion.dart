import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Floating greeting bubbles (Hello, Bonjour, مرحبا...) drifting upwards behind a hero, for
/// language schools; academies get skills symbols instead. Stops moving when the system asks
/// for reduced motion.
class LanguageMotionBackground extends StatefulWidget {
  final bool languages;
  final double opacity;

  const LanguageMotionBackground({super.key, this.languages = true, this.opacity = 1});

  static const greetings = [
    ('Hello', Color(0xFF38BDF8)),
    ('Bonjour', Color(0xFFF472B6)),
    ('مرحبا', Color(0xFF2DD4BF)),
    ('Hola', Color(0xFFFBBF24)),
    ('你好', Color(0xFFF87171)),
    ('Ciao', Color(0xFF34D399)),
    ('Hallo', Color(0xFFA78BFA)),
    ('こんにちは', Color(0xFFFB923C)),
    ('안녕', Color(0xFF60A5FA)),
    ('Olá', Color(0xFF4ADE80)),
    ('Привет', Color(0xFFE879F9)),
    ('Merhaba', Color(0xFFFACC15)),
    ('Azul', Color(0xFF22D3EE)),
  ];

  /// The trades academies and training centres teach.
  static const skills = [
    ('</>', Color(0xFF38BDF8)),
    ('AutoCAD', Color(0xFFF87171)),
    ('⚙', Color(0xFF94A3B8)),
    ('محاسبة', Color(0xFF2DD4BF)),
    ('PLC', Color(0xFFFBBF24)),
    ('▶ Montage', Color(0xFFA78BFA)),
    ('تسيير', Color(0xFF34D399)),
    ('طبخ', Color(0xFFFB923C)),
    ('ميكانيك', Color(0xFF60A5FA)),
    ('Σ', Color(0xFF4ADE80)),
    ('✎', Color(0xFFF472B6)),
    ('UI', Color(0xFFE879F9)),
  ];

  @override
  State<LanguageMotionBackground> createState() => _LanguageMotionBackgroundState();
}

class _LanguageMotionBackgroundState extends State<LanguageMotionBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 26));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.languages ? LanguageMotionBackground.greetings : LanguageMotionBackground.skills;
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              return Stack(clipBehavior: Clip.hardEdge, children: [
                for (var i = 0; i < words.length; i++) _bubble(words[i], i, words.length, t, w, h),
              ]);
            },
          );
        }),
      ),
    );
  }

  Widget _bubble((String, Color) word, int i, int count, double t, double w, double h) {
    final rnd = math.Random(i * 7919 + 13);
    final lane = (i + 0.5) / count;
    final speed = 0.6 + rnd.nextDouble() * 0.8;
    final start = rnd.nextDouble();
    final size = 11.0 + rnd.nextDouble() * 6;
    // Upward loop with a soft side-to-side sway.
    final progress = (start + t * speed) % 1.0;
    final y = h + 24 - progress * (h + 60);
    final x = lane * w + math.sin((t * speed * 2 + start) * math.pi * 2) * 16 - 30;
    final fade = math.sin(progress * math.pi).clamp(0.0, 1.0);
    final color = word.$2;

    return Positioned(
      left: x,
      top: y,
      child: Opacity(
        opacity: (fade * 0.85 * widget.opacity).clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: math.sin((t + start) * math.pi * 4) * 0.08,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
                bottomRight: Radius.circular(12),
                bottomLeft: Radius.circular(3),
              ),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Text(
              word.$1,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}

/// An illustration that gently floats up and down (respects reduced motion).
class FloatingArt extends StatefulWidget {
  final String asset;
  final double height;
  final double amplitude;
  final Duration period;

  const FloatingArt({
    super.key,
    required this.asset,
    this.height = 120,
    this.amplitude = 6,
    this.period = const Duration(seconds: 4),
  });

  @override
  State<FloatingArt> createState() => _FloatingArtState();
}

class _FloatingArtState extends State<FloatingArt> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final v = Curves.easeInOut.transform(_controller.value);
        return Transform.translate(
          offset: Offset(0, (v - 0.5) * 2 * widget.amplitude),
          child: Transform.rotate(angle: (v - 0.5) * 0.04, child: child),
        );
      },
      child: Image.asset(
        widget.asset,
        height: widget.height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => SizedBox(height: widget.height),
      ),
    );
  }
}

/// A number that counts up when it first appears.
class CountUpText extends StatelessWidget {
  final double value;
  final String suffix;
  final TextStyle style;

  const CountUpText({super.key, required this.value, this.suffix = '', required this.style});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text('${v.round()}$suffix', style: style),
    );
  }
}

/// A picture that slowly zooms and drifts (the "Ken Burns" effect); still when motion is reduced.
class KenBurnsImage extends StatefulWidget {
  final String asset;
  final Alignment alignment;

  const KenBurnsImage({super.key, required this.asset, this.alignment = Alignment.bottomCenter});

  @override
  State<KenBurnsImage> createState() => _KenBurnsImageState();
}

class _KenBurnsImageState extends State<KenBurnsImage> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 14));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final v = Curves.easeInOut.transform(_controller.value);
          return Transform.scale(
            scale: 1.0 + v * 0.08,
            alignment: Alignment(-0.4 + v * 0.8, 0.6),
            child: child,
          );
        },
        child: Image.asset(
          widget.asset,
          fit: BoxFit.cover,
          alignment: widget.alignment,
          errorBuilder: (_, __, ___) => const SizedBox(),
        ),
      ),
    );
  }
}
