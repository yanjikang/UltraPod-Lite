import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/input/pod_input_bus.dart';
import '../core/skin/skin_model.dart';

/// 经典 Click Wheel 拟物转盘组件：支持极坐标旋转滑动、5 键点击与震动反馈
class ClickWheel extends StatefulWidget {
  final SkinModel skin;
  final PodInputBus inputBus;
  final double size;

  const ClickWheel({
    super.key,
    required this.skin,
    required this.inputBus,
    this.size = 228,
  });

  @override
  State<ClickWheel> createState() => _ClickWheelState();
}

class _ClickWheelState extends State<ClickWheel> {
  double? _lastAngle;
  double? _touchAngle;
  double _accumulatedDelta = 0.0;
  bool _centerPressed = false;
  String? _pressedDirection;

  // 每滑动 18° 触发一次步进，接近原版 iPod 阻尼手感
  static const double _stepAngle = 18 * math.pi / 180;

  void _onPanStart(DragStartDetails details) {
    final angle = _calcAngle(details.localPosition);
    _lastAngle = angle;
    _accumulatedDelta = 0;
    setState(() => _touchAngle = angle);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final dist = (details.localPosition - center).distance;
    final innerR = widget.size * 0.19;
    final outerR = widget.size * 0.52;
    if (dist < innerR || dist > outerR) return;

    final current = _calcAngle(details.localPosition);
    if (_lastAngle == null) {
      _lastAngle = current;
      setState(() => _touchAngle = current);
      return;
    }

    var diff = current - _lastAngle!;
    if (diff > math.pi) diff -= 2 * math.pi;
    if (diff < -math.pi) diff += 2 * math.pi;

    _lastAngle = current;
    _accumulatedDelta += diff;
    setState(() => _touchAngle = current);

    while (_accumulatedDelta >= _stepAngle) {
      _accumulatedDelta -= _stepAngle;
      HapticFeedback.selectionClick();
      widget.inputBus.emit(PodInputAction.scrollNext);
    }
    while (_accumulatedDelta <= -_stepAngle) {
      _accumulatedDelta += _stepAngle;
      HapticFeedback.selectionClick();
      widget.inputBus.emit(PodInputAction.scrollPrev);
    }
  }

  void _onPanEnd(DragEndDetails _) {
    _lastAngle = null;
    _accumulatedDelta = 0;
    setState(() => _touchAngle = null);
  }

  double _calcAngle(Offset pos) {
    final center = widget.size / 2;
    return math.atan2(pos.dy - center, pos.dx - center);
  }

  void _triggerKey(String dir, PodInputAction action) {
    HapticFeedback.lightImpact();
    widget.inputBus.emit(action);
    setState(() => _pressedDirection = dir);
    Future.delayed(const Duration(milliseconds: 110), () {
      if (mounted && _pressedDirection == dir) {
        setState(() => _pressedDirection = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.skin;
    final sz = widget.size;
    final centerSz = sz * 0.36;

    return SizedBox(
      width: sz,
      height: sz,
      child: GestureDetector(
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.25, -0.3),
              radius: 0.95,
              colors: [
                s.wheelSurface.withValues(alpha: 0.95),
                s.wheelSurface,
                s.wheelInnerShadow,
              ],
              stops: const [0.0, 0.72, 1.0],
            ),
            image: (s.wheelBgBytes != null && s.wheelBgBytes!.isNotEmpty)
                ? DecorationImage(
                    image: MemoryImage(s.wheelBgBytes!),
                    fit: BoxFit.cover,
                  )
                : null,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
              BoxShadow(
                color: s.chassisHighlight.withValues(alpha: 0.25),
                blurRadius: 2,
                offset: const Offset(0, -1),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 手指滑过圆环时的实时跟手光晕
              if (_touchAngle != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment(
                            math.cos(_touchAngle!) * 0.72,
                            math.sin(_touchAngle!) * 0.72,
                          ),
                          radius: 0.42,
                          colors: [
                            s.accent.withValues(alpha: 0.30),
                            s.wheelIcon.withValues(alpha: 0.12),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              // 12 点: MENU
              Positioned(
                top: 12,
                child: _WheelButton(
                  label: 'MENU',
                  pressed: _pressedDirection == 'menu',
                  color: s.wheelIcon,
                  onTap: () => _triggerKey('menu', PodInputAction.menu),
                  onLongPress: () => _triggerKey('menu', PodInputAction.longPressMenu),
                ),
              ),
              // 6 点: PLAY / PAUSE
              Positioned(
                bottom: 12,
                child: _WheelIconButton(
                  icon: Icons.play_arrow,
                  secondIcon: Icons.pause,
                  pressed: _pressedDirection == 'play',
                  color: s.wheelIcon,
                  onTap: () => _triggerKey('play', PodInputAction.playPause),
                ),
              ),
              // 9 点: PREV
              Positioned(
                left: 12,
                child: _WheelIconButton(
                  icon: Icons.fast_rewind,
                  pressed: _pressedDirection == 'prev',
                  color: s.wheelIcon,
                  onTap: () => _triggerKey('prev', PodInputAction.prevTrack),
                ),
              ),
              // 3 点: NEXT
              Positioned(
                right: 12,
                child: _WheelIconButton(
                  icon: Icons.fast_forward,
                  pressed: _pressedDirection == 'next',
                  color: s.wheelIcon,
                  onTap: () => _triggerKey('next', PodInputAction.nextTrack),
                ),
              ),
              // 中心确认键
              GestureDetector(
                onTapDown: (_) => setState(() => _centerPressed = true),
                onTapUp: (_) {
                  setState(() => _centerPressed = false);
                  HapticFeedback.mediumImpact();
                  widget.inputBus.emit(PodInputAction.select);
                },
                onTapCancel: () => setState(() => _centerPressed = false),
                child: AnimatedScale(
                  scale: _centerPressed ? 0.94 : 1.0,
                  duration: const Duration(milliseconds: 80),
                  child: Container(
                    width: centerSz,
                    height: centerSz,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          s.wheelInnerShadow,
                          s.wheelCenter,
                        ],
                      ),
                      border: Border.all(
                        color: s.chassisBorder.withValues(alpha: 0.45),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WheelButton extends StatelessWidget {
  final String label;
  final bool pressed;
  final Color color;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _WheelButton({
    required this.label,
    required this.pressed,
    required this.color,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: AnimatedOpacity(
          opacity: pressed ? 0.45 : 1.0,
          duration: const Duration(milliseconds: 80),
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}

class _WheelIconButton extends StatelessWidget {
  final IconData icon;
  final IconData? secondIcon;
  final bool pressed;
  final Color color;
  final VoidCallback onTap;

  const _WheelIconButton({
    required this.icon,
    this.secondIcon,
    required this.pressed,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedOpacity(
          opacity: pressed ? 0.45 : 1.0,
          duration: const Duration(milliseconds: 80),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              if (secondIcon != null) Icon(secondIcon, size: 15, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
