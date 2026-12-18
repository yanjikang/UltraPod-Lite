import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/input/pod_input_bus.dart';
import '../core/skin/skin_model.dart';

/// 经典 Click Wheel 拟物转盘组件：
/// 支持极坐标角速度加速、松手轻惯性尾滑、跟手渐隐光晕、步进刻度脉冲、3D 物理翘板按压与震动反馈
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

class _ClickWheelState extends State<ClickWheel> with TickerProviderStateMixin {
  double? _lastAngle;
  double? _touchAngle;
  double _accumulatedDelta = 0.0;
  double _angularVelocity = 0.0;
  DateTime? _lastPanTime;

  bool _centerPressed = false;
  String? _pressedDirection;
  Timer? _directionReleaseTimer;

  late final AnimationController _glowCtrl;
  late final AnimationController _tickPulseCtrl;
  late final AnimationController _momentumCtrl;
  int _momentumTotalSteps = 0;
  int _momentumEmittedSteps = 0;
  int _momentumSign = 1;

  // 慢速精调步进 18°，快速连转自动加速收窄至 11°
  static const double _baseStepAngle = 18 * math.pi / 180;
  static const double _fastStepAngle = 11 * math.pi / 180;

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _tickPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _momentumCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(_onMomentumTick);
  }

  @override
  void dispose() {
    _directionReleaseTimer?.cancel();
    _glowCtrl.dispose();
    _tickPulseCtrl.dispose();
    _momentumCtrl.dispose();
    super.dispose();
  }

  void _cancelMomentum() {
    if (_momentumCtrl.isAnimating) {
      _momentumCtrl.stop();
    }
    _momentumTotalSteps = 0;
    _momentumEmittedSteps = 0;
  }

  void _onMomentumTick() {
    if (_momentumTotalSteps <= 0) return;
    final eased = Curves.decelerate.transform(_momentumCtrl.value);
    final targetSteps = (eased * _momentumTotalSteps).floor();
    while (_momentumEmittedSteps < targetSteps) {
      _momentumEmittedSteps++;
      HapticFeedback.selectionClick();
      _tickPulseCtrl.forward(from: 0.0);
      widget.inputBus.emit(
        _momentumSign > 0
            ? PodInputAction.scrollNext
            : PodInputAction.scrollPrev,
      );
    }
  }

  void _onPanStart(DragStartDetails details) {
    _cancelMomentum();
    final angle = _calcAngle(details.localPosition);
    _lastAngle = angle;
    _lastPanTime = DateTime.now();
    _accumulatedDelta = 0;
    _angularVelocity = 0;
    setState(() => _touchAngle = angle);
    _glowCtrl.forward();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final dist = (details.localPosition - center).distance;
    final innerR = widget.size * 0.19;
    final outerR = widget.size * 0.52;
    if (dist < innerR || dist > outerR) return;

    final current = _calcAngle(details.localPosition);
    final now = DateTime.now();
    if (_lastAngle == null) {
      _lastAngle = current;
      _lastPanTime = now;
      setState(() => _touchAngle = current);
      return;
    }

    var diff = current - _lastAngle!;
    if (diff > math.pi) diff -= 2 * math.pi;
    if (diff < -math.pi) diff += 2 * math.pi;

    final dtSec = _lastPanTime != null
        ? math.max(0.008, now.difference(_lastPanTime!).inMicroseconds / 1e6)
        : 0.016;
    final instantOmega = (diff / dtSec).clamp(-24.0, 24.0);
    _angularVelocity = _angularVelocity * 0.65 + instantOmega * 0.35;

    _lastAngle = current;
    _lastPanTime = now;
    _accumulatedDelta += diff;
    setState(() => _touchAngle = current);

    // 根据角速度动态调整阻尼步进：慢转精细 18°，快转顺滑 11°
    final speedFactor = (_angularVelocity.abs() / 6.5).clamp(0.0, 1.0);
    final effectiveStep =
        _baseStepAngle - (_baseStepAngle - _fastStepAngle) * speedFactor;

    while (_accumulatedDelta >= effectiveStep) {
      _accumulatedDelta -= effectiveStep;
      HapticFeedback.selectionClick();
      _tickPulseCtrl.forward(from: 0.0);
      widget.inputBus.emit(PodInputAction.scrollNext);
    }
    while (_accumulatedDelta <= -effectiveStep) {
      _accumulatedDelta += effectiveStep;
      HapticFeedback.selectionClick();
      _tickPulseCtrl.forward(from: 0.0);
      widget.inputBus.emit(PodInputAction.scrollPrev);
    }
  }

  void _onPanEnd(DragEndDetails _) {
    final releaseOmega = _angularVelocity;
    _lastAngle = null;
    _lastPanTime = null;
    _accumulatedDelta = 0;
    _angularVelocity = 0;
    _glowCtrl.reverse();

    // 快速甩动松手时触发克制的 1~3 格机械惯性尾滑
    if (releaseOmega.abs() > 3.6) {
      _momentumSign = releaseOmega > 0 ? 1 : -1;
      _momentumTotalSteps = ((releaseOmega.abs() - 2.6) / 3.2).round().clamp(1, 3);
      _momentumEmittedSteps = 0;
      _momentumCtrl.forward(from: 0.0);
    }
  }

  double _calcAngle(Offset pos) {
    final center = widget.size / 2;
    return math.atan2(pos.dy - center, pos.dx - center);
  }

  void _pressDirection(String dir) {
    _directionReleaseTimer?.cancel();
    setState(() => _pressedDirection = dir);
  }

  void _releaseDirection(String dir) {
    _directionReleaseTimer?.cancel();
    _directionReleaseTimer = Timer(const Duration(milliseconds: 90), () {
      if (mounted && _pressedDirection == dir) {
        setState(() => _pressedDirection = null);
      }
    });
  }

  void _triggerKey(String dir, PodInputAction action) {
    _cancelMomentum();
    HapticFeedback.lightImpact();
    widget.inputBus.emit(action);
    _pressDirection(dir);
    _releaseDirection(dir);
  }

  /// 计算四向实体翘板按压时的 3D 透视倾斜矩阵
  Matrix4 _buildTiltMatrix() {
    double rotX = 0.0;
    double rotY = 0.0;
    double scale = 1.0;

    switch (_pressedDirection) {
      case 'menu':
        rotX = -0.075;
        scale = 0.992;
        break;
      case 'play':
        rotX = 0.075;
        scale = 0.992;
        break;
      case 'prev':
        rotY = -0.075;
        scale = 0.992;
        break;
      case 'next':
        rotY = 0.075;
        scale = 0.992;
        break;
      default:
        break;
    }

    return Matrix4.identity()
      ..setEntry(3, 2, 0.0016)
      ..rotateX(rotX)
      ..rotateY(rotY)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.skin;
    final sz = widget.size;
    final centerSz = sz * 0.36;

    return SizedBox(
      width: sz,
      height: sz,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutBack,
        transform: _buildTiltMatrix(),
        transformAlignment: Alignment.center,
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
                  s.wheelSurface.withValues(alpha: 0.96),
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
              border: Border.all(
                color: s.chassisBorder.withValues(alpha: 0.65),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: s.screenBezel.withValues(alpha: 0.42),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: s.chassisHighlight.withValues(alpha: 0.32),
                  blurRadius: 2,
                  offset: const Offset(0, -1.2),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 细腻的物理内倒角微高光环 + 滑动跟手渐隐光晕 + 步进刻度微脉冲
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_glowCtrl, _tickPulseCtrl]),
                      builder: (context, _) {
                        return CustomPaint(
                          painter: _WheelSurfacePainter(
                            touchAngle: _touchAngle,
                            glowOpacity: _glowCtrl.value,
                            tickPulse: _tickPulseCtrl.value,
                            accentColor: s.accent,
                            iconColor: s.wheelIcon,
                            bevelHighlight: s.chassisHighlight,
                            innerShadow: s.wheelInnerShadow,
                          ),
                        );
                      },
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
                    onTapDown: () => _pressDirection('menu'),
                    onTapCancel: () => _releaseDirection('menu'),
                    onTap: () => _triggerKey('menu', PodInputAction.menu),
                    onLongPress: () =>
                        _triggerKey('menu', PodInputAction.longPressMenu),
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
                    onTapDown: () => _pressDirection('play'),
                    onTapCancel: () => _releaseDirection('play'),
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
                    onTapDown: () => _pressDirection('prev'),
                    onTapCancel: () => _releaseDirection('prev'),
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
                    onTapDown: () => _pressDirection('next'),
                    onTapCancel: () => _releaseDirection('next'),
                    onTap: () => _triggerKey('next', PodInputAction.nextTrack),
                  ),
                ),
                // 中心确认键（实体微凹光影 + 弹性缩放下沉）
                GestureDetector(
                  onTapDown: (_) {
                    _cancelMomentum();
                    setState(() => _centerPressed = true);
                  },
                  onTapUp: (_) {
                    setState(() => _centerPressed = false);
                    HapticFeedback.mediumImpact();
                    widget.inputBus.emit(PodInputAction.select);
                  },
                  onTapCancel: () => setState(() => _centerPressed = false),
                  child: AnimatedScale(
                    scale: _centerPressed ? 0.93 : 1.0,
                    duration: const Duration(milliseconds: 90),
                    curve: Curves.easeOutBack,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 90),
                      width: centerSz,
                      height: centerSz,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: _centerPressed
                              ? [s.wheelCenter, s.wheelInnerShadow]
                              : [s.wheelInnerShadow, s.wheelCenter],
                        ),
                        border: Border.all(
                          color: _centerPressed
                              ? s.accent.withValues(alpha: 0.45)
                              : s.chassisBorder.withValues(alpha: 0.55),
                          width: 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: s.screenBezel.withValues(
                              alpha: _centerPressed ? 0.14 : 0.30,
                            ),
                            blurRadius: _centerPressed ? 2 : 6,
                            offset: Offset(0, _centerPressed ? 1 : 2.5),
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
      ),
    );
  }
}

/// 转盘工业倒角微光、跟手渐隐光晕与步进刻度脉冲画笔
class _WheelSurfacePainter extends CustomPainter {
  final double? touchAngle;
  final double glowOpacity;
  final double tickPulse;
  final Color accentColor;
  final Color iconColor;
  final Color bevelHighlight;
  final Color innerShadow;

  const _WheelSurfacePainter({
    required this.touchAngle,
    required this.glowOpacity,
    required this.tickPulse,
    required this.accentColor,
    required this.iconColor,
    required this.bevelHighlight,
    required this.innerShadow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // 极细腻的同心拉丝金属微纹路（CNC 车削触控环质感）
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;
    for (var frac = 0.44; frac <= 0.92; frac += 0.065) {
      groovePaint.color = bevelHighlight.withValues(alpha: 0.065);
      canvas.drawCircle(center, radius * frac, groovePaint);
    }

    // 外圈极克制的 1px 金属斜角内高光
    final bevelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          bevelHighlight.withValues(alpha: 0.42),
          innerShadow.withValues(alpha: 0.28),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius - 1));
    canvas.drawCircle(center, radius - 1.2, bevelPaint);

    // 柔和渐隐的跟手光晕
    if (touchAngle != null && glowOpacity > 0.01) {
      final gx = center.dx + math.cos(touchAngle!) * radius * 0.72;
      final gy = center.dy + math.sin(touchAngle!) * radius * 0.72;
      final glowRadius = radius * 0.44;
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            accentColor.withValues(alpha: 0.30 * glowOpacity),
            iconColor.withValues(alpha: 0.12 * glowOpacity),
            accentColor.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(
          Rect.fromCircle(center: Offset(gx, gy), radius: glowRadius),
        );
      canvas.drawCircle(Offset(gx, gy), glowRadius, glowPaint);
    }

    // 触发一格步进时在外圈闪过的细微刻度光弧脉冲
    if (touchAngle != null && tickPulse > 0.0 && tickPulse < 1.0) {
      final pulseAlpha = (1.0 - tickPulse) * 0.65;
      final sweep = 0.22 + tickPulse * 0.18;
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = accentColor.withValues(alpha: pulseAlpha);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 4.5),
        touchAngle! - sweep / 2,
        sweep,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WheelSurfacePainter oldDelegate) {
    return oldDelegate.touchAngle != touchAngle ||
        oldDelegate.glowOpacity != glowOpacity ||
        oldDelegate.tickPulse != tickPulse ||
        oldDelegate.accentColor != accentColor;
  }
}

class _WheelButton extends StatelessWidget {
  final String label;
  final bool pressed;
  final Color color;
  final VoidCallback onTapDown;
  final VoidCallback onTapCancel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _WheelButton({
    required this.label,
    required this.pressed,
    required this.color,
    required this.onTapDown,
    required this.onTapCancel,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => onTapDown(),
      onTapCancel: onTapCancel,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: AnimatedScale(
          scale: pressed ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 80),
          child: AnimatedOpacity(
            opacity: pressed ? 0.55 : 1.0,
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
      ),
    );
  }
}

class _WheelIconButton extends StatelessWidget {
  final IconData icon;
  final IconData? secondIcon;
  final bool pressed;
  final Color color;
  final VoidCallback onTapDown;
  final VoidCallback onTapCancel;
  final VoidCallback onTap;

  const _WheelIconButton({
    required this.icon,
    this.secondIcon,
    required this.pressed,
    required this.color,
    required this.onTapDown,
    required this.onTapCancel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => onTapDown(),
      onTapCancel: onTapCancel,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedScale(
          scale: pressed ? 0.90 : 1.0,
          duration: const Duration(milliseconds: 80),
          child: AnimatedOpacity(
            opacity: pressed ? 0.55 : 1.0,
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
      ),
    );
  }
}
