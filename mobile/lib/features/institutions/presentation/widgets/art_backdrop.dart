import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'language_motion.dart';

/// The pictures of the languages and academies branch, in the order they are shown.
class LanguageArt {
  static const people = 'assets/images/languages/greetings_people.webp';
  static const hands = 'assets/images/languages/greetings_hands.webp';
  static const school = 'assets/images/languages/online_school.webp';
  static const lineart = 'assets/images/languages/language_lineart.webp';

  static const languages = [people, hands, school, lineart];
  static const academies = [school, lineart, people, hands];

  static List<String> forTrack(bool languages) => languages ? LanguageArt.languages : academies;
}

/// A living background: the branch's pictures crossfade one into the next while each slowly
/// zooms and drifts, soft colored lights move behind them, and greeting bubbles float up.
/// [dim] darkens it so text stays readable (0 = full picture, 1 = black). Everything stands
/// still when the system asks for reduced motion.
class ArtBackdrop extends StatefulWidget {
  final List<String> images;
  final double dim;
  final bool bubbles;
  final bool languages;
  final Duration slide;
  final Alignment fadeTo;
  final double bubbleOpacity;

  const ArtBackdrop({
    super.key,
    this.images = LanguageArt.languages,
    this.dim = 0.35,
    this.bubbles = true,
    this.languages = true,
    this.slide = const Duration(seconds: 7),
    this.fadeTo = Alignment.bottomCenter,
    this.bubbleOpacity = 0.9,
  });

  @override
  State<ArtBackdrop> createState() => _ArtBackdropState();
}

class _ArtBackdropState extends State<ArtBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.slide * math.max(1, widget.images.length),
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_still) {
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
    final images = widget.images;
    return RepaintBoundary(
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF070B14)),
        if (!_still) _Aurora(controller: _controller),
        if (images.isNotEmpty)
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final count = images.length;
              final position = _still ? 0.0 : _controller.value * count;
              final index = position.floor() % count;
              final local = position - position.floor(); // 0..1 inside the current slide
              const fade = 0.18; // the last part of a slide crossfades into the next
              final nextOpacity = count < 2 ? 0.0 : ((local - (1 - fade)) / fade).clamp(0.0, 1.0);
              return Stack(fit: StackFit.expand, children: [
                _slide(images[index], index, local),
                if (nextOpacity > 0)
                  Opacity(
                    opacity: Curves.easeInOut.transform(nextOpacity),
                    child: _slide(images[(index + 1) % count], index + 1, 0),
                  ),
              ]);
            },
          ),
        // Readability: an even dim plus a deeper shade where the content sits.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-widget.fadeTo.x, -widget.fadeTo.y),
              end: widget.fadeTo,
              colors: [
                Color.fromRGBO(7, 11, 20, (widget.dim * 0.55).clamp(0.0, 1.0)),
                Color.fromRGBO(7, 11, 20, (widget.dim * 1.15).clamp(0.0, 1.0)),
              ],
            ),
          ),
        ),
        if (widget.bubbles) LanguageMotionBackground(languages: widget.languages, opacity: widget.bubbleOpacity),
      ]),
    );
  }

  /// One picture with its slow zoom and drift (the direction alternates between slides).
  Widget _slide(String asset, int index, double t) {
    final eased = Curves.easeInOut.transform(t.clamp(0.0, 1.0));
    final dir = index.isEven ? 1.0 : -1.0;
    return Transform.scale(
      scale: 1.06 + eased * 0.1,
      alignment: Alignment(dir * (0.6 - eased * 1.2), index % 3 == 0 ? 0.4 : -0.2),
      child: Image.asset(
        asset,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const SizedBox(),
      ),
    );
  }
}

/// Soft colored lights drifting slowly (teal, violet, amber).
class _Aurora extends StatelessWidget {
  final Animation<double> controller;
  const _Aurora({required this.controller});

  static const _blobs = [
    (Color(0xFF2DD4BF), 0.0, 1.0),
    (Color(0xFF8B5CF6), 2.1, 2.0),
    (Color(0xFFF59E0B), 4.2, 1.0),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final h = box.maxHeight;
      final size = math.max(w, h) * 0.7;
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = controller.value * math.pi * 2;
          return Stack(children: [
            for (final b in _blobs)
              Positioned(
                left: w * (0.5 + 0.38 * math.cos(t * b.$3 + b.$2)) - size / 2,
                top: h * (0.5 + 0.34 * math.sin(t * b.$3 + b.$2)) - size / 2,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [b.$1.withValues(alpha: 0.35), b.$1.withValues(alpha: 0)]),
                  ),
                ),
              ),
          ]);
        },
      );
    });
  }
}

/// Text with a light sweeping across it (for hero titles).
class ShimmerText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final int maxLines;

  const ShimmerText(this.text, {super.key, required this.style, this.maxLines = 2});

  @override
  State<ShimmerText> createState() => _ShimmerTextState();
}

class _ShimmerTextState extends State<ShimmerText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 4));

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
    final text = Text(widget.text, maxLines: widget.maxLines, overflow: TextOverflow.ellipsis, style: widget.style);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final x = -1.5 + _controller.value * 3;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(x - 0.5, -0.3),
            end: Alignment(x + 0.5, 0.3),
            colors: [
              widget.style.color ?? Colors.white,
              const Color(0xFFFDE68A),
              widget.style.color ?? Colors.white,
            ],
            stops: const [0.35, 0.5, 0.65],
          ).createShader(rect),
          child: child,
        );
      },
      child: text,
    );
  }
}
