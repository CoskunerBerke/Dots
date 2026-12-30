import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';

/// Dream Games-style animated "Connect Games" studio splash overlay.
///
/// Renders on the warm sunlit parchment canvas (`#FCF6E6`), gently springs the
/// studio mark in (~340ms), holds calmly (~850ms), and crossfades smoothly
/// (~320ms) directly onto the playable board. Tapping anywhere dismisses
/// immediately, and `MediaQuery.disableAnimationsOf(context)` is respected.
class StudioSplashOverlay extends StatefulWidget {
  const StudioSplashOverlay({
    super.key,
    required this.onCompleted,
    this.enterDuration = const Duration(milliseconds: 340),
    this.holdDuration = const Duration(milliseconds: 850),
    this.exitDuration = const Duration(milliseconds: 320),
  });

  final VoidCallback onCompleted;
  final Duration enterDuration;
  final Duration holdDuration;
  final Duration exitDuration;

  @override
  State<StudioSplashOverlay> createState() => _StudioSplashOverlayState();
}

class _StudioSplashOverlayState extends State<StudioSplashOverlay>
    with TickerProviderStateMixin {
  static const String _logoAssetPath =
      'assets/branding/connect_games_logo.png';

  late final AnimationController _enterController;
  late final AnimationController _exitController;
  late final Animation<double> _enterOpacity;
  late final Animation<double> _enterScale;
  late final Animation<double> _exitOpacity;
  late final Animation<double> _exitScale;

  Timer? _holdTimer;
  bool _started = false;
  bool _isReducedMotion = false;
  bool _exiting = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();

    _enterController = AnimationController(
      vsync: this,
      duration: widget.enterDuration,
    );
    _exitController = AnimationController(
      vsync: this,
      duration: widget.exitDuration,
    );

    _enterOpacity = CurvedAnimation(
      parent: _enterController,
      curve: DotsMotion.calmOut,
    );
    _enterScale = Tween<double>(begin: 0.93, end: 1.0).animate(
      CurvedAnimation(
        parent: _enterController,
        curve: DotsSpringCurve(DotsMotion.sheetModal, durationSeconds: 0.34),
      ),
    );

    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _exitController,
        curve: Curves.easeOutCubic,
      ),
    );
    _exitScale = Tween<double>(begin: 1.0, end: 1.035).animate(
      CurvedAnimation(
        parent: _exitController,
        curve: Curves.easeOutCubic,
      ),
    );

    _enterController.addStatusListener(_onEnterStatus);
    _exitController.addStatusListener(_onExitStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _startChoreography();
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _enterController.removeStatusListener(_onEnterStatus);
    _exitController.removeStatusListener(_onExitStatus);
    _enterController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  void _startChoreography() {
    _isReducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_isReducedMotion) {
      _enterController.value = 1.0;
      _holdTimer?.cancel();
      _holdTimer = Timer(const Duration(milliseconds: 450), _completeOnce);
      return;
    }
    unawaited(_enterController.forward());
  }

  void _onEnterStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        !_isReducedMotion &&
        !_exiting &&
        !_completed) {
      _holdTimer?.cancel();
      _holdTimer = Timer(widget.holdDuration, _beginExit);
    }
  }

  void _onExitStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _completeOnce();
    }
  }

  void _beginExit({Duration? customDuration}) {
    if (_exiting || _completed || !mounted) {
      return;
    }
    _exiting = true;
    _holdTimer?.cancel();

    final bool reducedMotion =
        _isReducedMotion || MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      _completeOnce();
      return;
    }

    if (customDuration != null) {
      unawaited(
        _exitController.animateTo(
          1.0,
          duration: customDuration,
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      unawaited(_exitController.forward());
    }
  }

  void _handleTapSkip() {
    if (_completed) {
      return;
    }
    _holdTimer?.cancel();
    if (!_exiting) {
      // Set `_exiting = true` via `_beginExit` / guard before snapping enter
      // controller so `_onEnterStatus` can never schedule an orphaned timer.
      _exiting = true;
      _enterController.value = 1.0;
      final bool reducedMotion =
          _isReducedMotion || MediaQuery.disableAnimationsOf(context);
      if (reducedMotion) {
        _completeOnce();
        return;
      }
      unawaited(
        _exitController.animateTo(
          1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      _completeOnce();
    }
  }

  void _completeOnce() {
    if (_completed || !mounted) {
      return;
    }
    _completed = true;
    _holdTimer?.cancel();
    widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: DotsCopy.studioName,
      container: true,
      child: GestureDetector(
        key: const ValueKey<String>('studio_splash_overlay'),
        behavior: HitTestBehavior.opaque,
        onTap: _handleTapSkip,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            _enterController,
            _exitController,
          ]),
          builder: (BuildContext context, Widget? child) {
            final double overlayOpacity = _exitOpacity.value.clamp(0.0, 1.0);
            final double markOpacity = _enterOpacity.value.clamp(0.0, 1.0);
            final double markScale = _enterScale.value * _exitScale.value;

            return Opacity(
              opacity: overlayOpacity,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.0, -0.06),
                    radius: 1.05,
                    colors: <Color>[
                      Color(0xFFFDF8EB),
                      DotsColors.canvasWarm,
                      Color(0xFFFAF1DC),
                    ],
                    stops: <double>[0.0, 0.58, 1.0],
                  ),
                ),
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Opacity(
                        opacity: markOpacity,
                        child: Transform.scale(
                          scale: markScale,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          child: ConstrainedBox(
            constraints: MediaQuery.sizeOf(context).shortestSide >= 600.0
                ? const BoxConstraints(maxWidth: 340, maxHeight: 215)
                : const BoxConstraints(maxWidth: 270, maxHeight: 170),
            child: Image.asset(
              _logoAssetPath,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              errorBuilder: (
                BuildContext context,
                Object error,
                StackTrace? stackTrace,
              ) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'Connect',
                      style: DotsTypography.display(
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        color: DotsColors.inkPrimary,
                      ),
                    ),
                    Text(
                      'GAMES',
                      style: DotsTypography.levelHeader(
                        fontSize: 15,
                        color: DotsColors.inkSecondary,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
