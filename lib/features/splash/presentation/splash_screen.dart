import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_icecream/features/shell/presentation/session_root.dart';
import 'package:video_player/video_player.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.duration = const Duration(milliseconds: 2800),
  });

  final Duration duration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<Offset> _slide;

  VideoPlayerController? _video;
  Timer? _timer;
  bool _hasNavigated = false;
  bool _videoReady = false;

  static const _pink = Color(0xFFEE1373);
  static const _videoAsset = 'assets/videos/sheetal_delivery_HD.mp4';

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: _pink,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
    _scale = Tween<double>(begin: 0.94, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.85, curve: Curves.easeOutCubic),
      ),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.05, 1, curve: Curves.easeOutCubic),
      ),
    );

    _controller.forward();
    _initVideo();
    // Fallback if video fails / never finishes.
    _timer = Timer(
      widget.duration + const Duration(seconds: 6),
      _navigateToHome,
    );
  }

  Future<void> _initVideo() async {
    final video = VideoPlayerController.asset(_videoAsset);
    _video = video;

    try {
      await video.initialize();
      if (!mounted || _hasNavigated) {
        await video.dispose();
        return;
      }

      video
        ..setLooping(false)
        ..setVolume(0);
      video.addListener(_onVideoTick);

      setState(() => _videoReady = true);
      await video.play();
    } catch (_) {
      // Keep previous image fallback; timer still navigates.
      if (mounted) setState(() => _videoReady = false);
      _timer?.cancel();
      _timer = Timer(widget.duration, _navigateToHome);
    }
  }

  void _onVideoTick() {
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    final pos = v.value.position;
    final dur = v.value.duration;
    if (dur > Duration.zero && pos >= dur - const Duration(milliseconds: 120)) {
      _navigateToHome();
    }
  }

  void _navigateToHome() {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;
    _timer?.cancel();
    _video?.removeListener(_onVideoTick);

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, animation, _) => const SessionRoot(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 480),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    final v = _video;
    _video = null;
    v?.removeListener(_onVideoTick);
    v?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final video = _video;

    return GestureDetector(
      onTap: _navigateToHome,
      child: Scaffold(
        backgroundColor: _pink,
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return FadeTransition(
              opacity: _fade,
              child: SlideTransition(
                position: _slide,
                child: ScaleTransition(
                  scale: _scale,
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      children: [
                        SizedBox(height: size.height * 0.02),
                        // Brand logo — pink jpeg matches splash, no black box
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Image.asset(
                            'assets/images/sheetal_mart_logo.jpeg',
                            height: size.height * 0.25,
                            fit: BoxFit.contain,
                          ),
                        ),
                        SizedBox(height: size.height * 0.01),
                        // Hero fills the rest — white stage so animation pops
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(36),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.18),
                                    blurRadius: 28,
                                    offset: const Offset(0, -6),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(36),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        20,
                                        8,
                                        56,
                                      ),
                                      child: _videoReady &&
                                              video != null &&
                                              video.value.isInitialized
                                          ? FittedBox(
                                              fit: BoxFit.contain,
                                              child: SizedBox(
                                                width: video.value.size.width,
                                                height: video.value.size.height,
                                                child: VideoPlayer(video),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    if (!_videoReady)
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            bottom:
                                                18 +
                                                MediaQuery.paddingOf(context)
                                                    .bottom,
                                          ),
                                          child: const SizedBox(
                                            width: 26,
                                            height: 26,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.6,
                                              color: _pink,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
