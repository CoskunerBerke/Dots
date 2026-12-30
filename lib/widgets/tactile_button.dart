import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';

/// Dream Games style 3D-extruded tactile keycap button with physical spring
/// depression (`DotsMotion.buttonPress`) and bottom shadow lip compression.
class TactileKeycapButton extends StatefulWidget {
  const TactileKeycapButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.width,
    this.height = 52,
    this.borderRadius = 16,
    this.lipHeight = 4.0,
    this.faceColor = DotsColors.actionBtnFace,
    this.lipColor = DotsColors.actionBtnLip,
    this.disabledFaceColor = DotsColors.actionBtnDisabled,
    this.disabledLipColor = DotsColors.actionBtnDisabledLip,
    this.borderColor = DotsColors.pillBorder,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.tooltip,
    this.semanticLabel,
    this.highlightRim = true,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final double? width;
  final double height;
  final double borderRadius;
  final double lipHeight;
  final Color faceColor;
  final Color lipColor;
  final Color disabledFaceColor;
  final Color disabledLipColor;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;
  final String? tooltip;
  final String? semanticLabel;
  final bool highlightRim;

  @override
  State<TactileKeycapButton> createState() => _TactileKeycapButtonState();
}

class _TactileKeycapButtonState extends State<TactileKeycapButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressController;
  bool _isPressed = false;

  bool get _enabled => widget.onPressed != null;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(covariant TactileKeycapButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Never leave a keycap stuck depressed if disabled mid-press.
    if (!_enabled && (_isPressed || _pressController.value.abs() > 0.001)) {
      _isPressed = false;
      _animateTo(0.0);
    }
  }

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    final SpringSimulation sim = SpringSimulation(
      DotsMotion.buttonPress,
      _pressController.value,
      target,
      0.0,
    );
    _pressController.animateWith(sim);
  }

  void _handleTapDown(TapDownDetails _) {
    if (!_enabled) return;
    _isPressed = true;
    _animateTo(1.0);
  }

  void _handleTapUp(TapUpDetails _) {
    if (!_enabled) return;
    _isPressed = false;
    _animateTo(0.0);
    widget.onPressed?.call();
  }

  void _handleTapCancel() {
    if (!_isPressed) return;
    _isPressed = false;
    _animateTo(0.0);
  }

  @override
  Widget build(BuildContext context) {
    final Color effectiveFace =
        _enabled ? widget.faceColor : widget.disabledFaceColor;
    final Color effectiveLip =
        _enabled ? widget.lipColor : widget.disabledLipColor;

    Widget content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _enabled ? _handleTapDown : null,
      onTapUp: _enabled ? _handleTapUp : null,
      onTapCancel: _enabled ? _handleTapCancel : null,
      child: AnimatedBuilder(
        animation: _pressController,
        builder: (BuildContext context, Widget? child) {
          final double progress = _pressController.value.clamp(0.0, 1.15);
          final double translateY =
              (widget.lipHeight * 0.85 * progress).clamp(0.0, widget.lipHeight);
          final double totalHeight = widget.height + widget.lipHeight;

          return SizedBox(
            width: widget.width,
            height: totalHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                // Bottom 3D extrusion lip
                Positioned(
                  left: 0,
                  right: 0,
                  top: widget.lipHeight,
                  height: widget.height,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: effectiveLip,
                      borderRadius: BorderRadius.circular(widget.borderRadius),
                      boxShadow: _enabled
                          ? const <BoxShadow>[
                              BoxShadow(
                                color: Color(0x164A3F35),
                                offset: Offset(0, 3),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
                // Animated top keycap face
                Positioned(
                  left: 0,
                  right: 0,
                  top: translateY,
                  height: widget.height,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: widget.padding,
                    decoration: BoxDecoration(
                      color: effectiveFace,
                      borderRadius: BorderRadius.circular(widget.borderRadius),
                      border: widget.borderColor != null
                          ? Border.all(
                              color: _enabled
                                  ? widget.borderColor!
                                  : widget.borderColor!.withOpacity(0.55),
                              width: 1.2,
                            )
                          : null,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        if (widget.highlightRim && _enabled)
                          Positioned(
                            left: 6,
                            right: 6,
                            top: 2,
                            height: 2.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.35),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: _enabled ? 1.0 : 0.42,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        child: widget.child,
      ),
    );

    if (widget.tooltip != null) {
      content = Tooltip(message: widget.tooltip!, child: content);
    }

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      child: content,
    );
  }
}

/// Bottom action dock button with icon keycap and optional serene micro-label.
class TactileDockAction extends StatelessWidget {
  const TactileDockAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.iconColor = DotsColors.inkPrimary,
    this.badgeText,
    this.accentGlow = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color iconColor;
  final String? badgeText;
  final bool accentGlow;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final double keyWidth = compact ? 52 : 60;
    final double keyHeight = compact ? 42 : 50;
    final double iconSize = compact ? 21 : 24;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            TactileKeycapButton(
              width: keyWidth,
              height: keyHeight,
              borderRadius: compact ? 14 : 16,
              lipHeight: compact ? 3.5 : 4.0,
              padding: EdgeInsets.zero,
              faceColor: accentGlow
                  ? const Color(0xFFF9EED2)
                  : DotsColors.actionBtnFace,
              lipColor: accentGlow
                  ? const Color(0xFFE3CEA0)
                  : DotsColors.actionBtnLip,
              borderColor: accentGlow
                  ? DotsColors.hintGlow.withOpacity(0.55)
                  : DotsColors.pillBorder,
              semanticLabel: label,
              onPressed: onPressed,
              child: Icon(
                icon,
                size: iconSize,
                color: enabled ? iconColor : DotsColors.inkMuted,
              ),
            ),
            if (badgeText != null)
              Positioned(
                right: -5,
                top: -5,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: DotsColors.hintGlow,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: DotsColors.canvasWarm,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      badgeText!,
                      style: DotsTypography.tabular(
                        fontSize: 10,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: compact ? 4 : 6),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: enabled ? 1.0 : 0.45,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DotsTypography.body(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w700,
              color: DotsColors.inkSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
