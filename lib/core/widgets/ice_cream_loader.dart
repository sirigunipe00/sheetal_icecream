import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';

/// Myntra/Blinkit-style animated ice cream loader used across the app
/// instead of [CircularProgressIndicator].
class IceCreamLoader extends StatefulWidget {
  const IceCreamLoader({
    super.key,
    this.size = 64,
    this.label,
    this.compact = false,
  });

  /// Compact inline variant for buttons, chips, and small slots.
  const IceCreamLoader.small({
    super.key,
    this.size = 22,
  })  : label = null,
        compact = true;

  final double size;
  final String? label;
  final bool compact;

  static const List<String> _assets = [
    'assets/images/Boll-Top-Cone.png',
    'assets/images/Big-Cup-Butterscotch.png',
    'assets/images/Candy-Alphonso-Mango.png',
    'assets/images/Anjeer-Kulfi.png',
    'assets/images/750ml-tub-kesar-pista.png',
  ];

  @override
  State<IceCreamLoader> createState() => _IceCreamLoaderState();
}

class _IceCreamLoaderState extends State<IceCreamLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce;
  late final Animation<double> _scale;
  Timer? _cycleTimer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _bounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);

    _scale = Tween<double>(begin: 0.90, end: 1.06).animate(
      CurvedAnimation(parent: _bounce, curve: Curves.easeInOut),
    );

    _cycleTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (!mounted) return;
      setState(() => _index = (_index + 1) % IceCreamLoader._assets.length);
    });
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final img = AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: anim, child: child),
      ),
      child: Image.asset(
        IceCreamLoader._assets[_index],
        key: ValueKey(_index),
        width: widget.compact ? widget.size : widget.size * 0.72,
        height: widget.compact ? widget.size : widget.size * 0.72,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(
          Icons.icecream_rounded,
          size: widget.size * 0.65,
          color: AppColors.primary,
        ),
      ),
    );

    if (widget.compact) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: ScaleTransition(
          scale: _scale,
          child: Center(child: img),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ScaleTransition(
          scale: _scale,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFFFEEF6),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.22),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: img,
          ),
        ),
        if (widget.label != null && widget.label!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            widget.label!,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.softMuted,
            ),
          ),
        ],
      ],
    );
  }
}
