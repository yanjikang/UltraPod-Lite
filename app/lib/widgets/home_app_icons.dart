import 'dart:math' as math;
import 'package:flutter/material.dart';

/// 主页五枚工业风 3D 拟物图标类型
enum HomeAppIconKind {
  music,
  albumFlow,
  voiceMemos,
  nowPlaying,
  settings,
}

/// 旗舰 Hi-Fi 随身听主页图标渲染器：
/// - `music` / `albumFlow` 使用 1024px 微距写实 3D 渲染图资源
/// - 其余三枚采用与前两枚同一套演播室左上光影规范的高精 3D 金属/玻璃 CustomPainter
class HomeAppIconArtwork extends StatelessWidget {
  final HomeAppIconKind kind;
  final double size;

  const HomeAppIconArtwork({
    super.key,
    required this.kind,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    switch (kind) {
      case HomeAppIconKind.music:
        return Image.asset(
          'assets/icons/music.jpg',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => CustomPaint(
            size: Size.square(size),
            painter: const _FallbackMusicVinylPainter(),
          ),
        );
      case HomeAppIconKind.albumFlow:
        return Image.asset(
          'assets/icons/album_flow.jpg',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => CustomPaint(
            size: Size.square(size),
            painter: const _FallbackAlbumFlowPainter(),
          ),
        );
      case HomeAppIconKind.voiceMemos:
        return CustomPaint(
          size: Size.square(size),
          painter: const _VoiceMemosIconPainter(),
        );
      case HomeAppIconKind.nowPlaying:
        return CustomPaint(
          size: Size.square(size),
          painter: const _NowPlayingIconPainter(),
        );
      case HomeAppIconKind.settings:
        return CustomPaint(
          size: Size.square(size),
          painter: const _SettingsDialIconPainter(),
        );
    }
  }
}

/// 绘制统一的阳极氧化铝喷砂底面（左上柔和演播室光 + 四周微暗角）
void _paintAnodizedBase(
  Canvas canvas,
  Size size, {
  required Color highlight,
  required Color mid,
  required Color edge,
}) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.48, -0.52),
        radius: 1.38,
        colors: [highlight, mid, edge],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(rect),
  );
  // 极细腻金属颗粒感横纹
  final grainPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.022)
    ..strokeWidth = 0.6;
  for (var y = 0.0; y < size.height; y += 3.0) {
    canvas.drawLine(Offset(0, y), Offset(size.width, y), grainPaint);
  }
}

/// 语音备忘录：温润焦糖古铜阳极氧化铝底面 + Braun/Shure 风格拉丝银钛电容麦克风 + 微光 REC 灯点
class _VoiceMemosIconPainter extends CustomPainter {
  const _VoiceMemosIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    _paintAnodizedBase(
      canvas,
      size,
      highlight: const Color(0xFFD67B3A),
      mid: const Color(0xFF9A4618),
      edge: const Color(0xFF4F2009),
    );

    final cx = s * 0.5;
    final capsuleRect = Rect.fromCenter(
      center: Offset(cx, s * 0.40),
      width: s * 0.34,
      height: s * 0.46,
    );
    final capsuleRRect = RRect.fromRectAndRadius(
      capsuleRect,
      Radius.circular(s * 0.17),
    );

    // 接触投影
    canvas.drawRRect(
      capsuleRRect.shift(Offset(s * 0.03, s * 0.06)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.06),
    );

    // 支架 U 型弧与底座
    final yokeStroke = s * 0.038;
    final yokeRect = Rect.fromCenter(
      center: Offset(cx, s * 0.44),
      width: s * 0.48,
      height: s * 0.44,
    );
    // U 型支架投影
    canvas.drawArc(
      yokeRect.shift(Offset(s * 0.02, s * 0.04)),
      0.12,
      math.pi - 0.24,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = yokeStroke
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.03),
    );
    // 拉丝银灰 U 型支架
    canvas.drawArc(
      yokeRect,
      0.12,
      math.pi - 0.24,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = yokeStroke
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [
            Color(0xFFE7E9EE),
            Color(0xFF9EA4B0),
            Color(0xFF5D626E),
          ],
        ).createShader(yokeRect),
    );

    // 支撑短柱与底座
    final stemRect = Rect.fromCenter(
      center: Offset(cx, s * 0.72),
      width: s * 0.075,
      height: s * 0.14,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(stemRect, Radius.circular(s * 0.02)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [
            Color(0xFFD5D8DF),
            Color(0xFF8C929E),
            Color(0xFF454952),
          ],
        ).createShader(stemRect),
    );

    final baseRect = Rect.fromCenter(
      center: Offset(cx, s * 0.80),
      width: s * 0.36,
      height: s * 0.068,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect.shift(Offset(0, s * 0.025)),
          Radius.circular(s * 0.035)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.035),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect, Radius.circular(s * 0.034)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFF3E414A),
            Color(0xFF1D1F25),
            Color(0xFF111216),
          ],
        ).createShader(baseRect),
    );

    // 底座微光国际橙 REC 指示灯点
    final ledCenter = Offset(cx + s * 0.105, s * 0.80);
    canvas.drawCircle(
      ledCenter,
      s * 0.032,
      Paint()
        ..color = const Color(0xFFFF5630).withValues(alpha: 0.48)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.025),
    );
    canvas.drawCircle(
      ledCenter,
      s * 0.014,
      Paint()..color = const Color(0xFFFF6E4A),
    );

    // 麦克风金属机身主体
    canvas.drawRRect(
      capsuleRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [
            Color(0xFFF0F2F5),
            Color(0xFFB5BAC4),
            Color(0xFF6B707B),
            Color(0xFF4B4F58),
          ],
          stops: const [0.0, 0.34, 0.78, 1.0],
        ).createShader(capsuleRect),
    );

    // 上半部分细密金属编织网罩（深灰腔体 + 交叉拉丝网线）
    canvas.save();
    canvas.clipRRect(capsuleRRect);
    final grilleBottom = s * 0.46;
    final grilleRect = Rect.fromLTWH(
      capsuleRect.left,
      capsuleRect.top,
      capsuleRect.width,
      grilleBottom - capsuleRect.top,
    );
    canvas.drawRect(
      grilleRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 1.15,
          colors: const [
            Color(0xFF686D77),
            Color(0xFF282B32),
            Color(0xFF14161B),
          ],
        ).createShader(grilleRect),
    );
    final meshPaint = Paint()
      ..color = const Color(0xFFE1E5EC).withValues(alpha: 0.28)
      ..strokeWidth = s * 0.008;
    final step = s * 0.032;
    for (var y = grilleRect.top; y <= grilleRect.bottom + s * 0.2; y += step) {
      canvas.drawLine(
        Offset(grilleRect.left - step, y),
        Offset(grilleRect.right + step, y - grilleRect.width),
        meshPaint,
      );
      canvas.drawLine(
        Offset(grilleRect.left - step, y - grilleRect.width),
        Offset(grilleRect.right + step, y),
        meshPaint,
      );
    }
    // 网罩与机身之间的精雕金属腰环
    canvas.drawRect(
      Rect.fromLTWH(capsuleRect.left, grilleBottom - s * 0.012,
          capsuleRect.width, s * 0.028),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFA7ACB8),
            Color(0xFF4F535E),
          ],
        ).createShader(capsuleRect),
    );
    // 左上边缘细微高光
    canvas.drawRRect(
      capsuleRRect.deflate(s * 0.006),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.01
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.45),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(capsuleRect),
    );
    canvas.restore();

    // 两侧小转轴螺钉
    for (final side in [-1.0, 1.0]) {
      final screwPos = Offset(cx + side * s * 0.23, s * 0.46);
      canvas.drawCircle(
        screwPos,
        s * 0.026,
        Paint()..color = const Color(0xFF2D3038),
      );
      canvas.drawCircle(
        screwPos.translate(-s * 0.004, -s * 0.004),
        s * 0.015,
        Paint()..color = const Color(0xFFCBD0DA),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 正在播放：深邃孔雀青翠阳极氧化底面 + 5 根 3D 磨砂石英玻璃声波音柱 + 珊瑚暖色峰值点
class _NowPlayingIconPainter extends CustomPainter {
  const _NowPlayingIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    _paintAnodizedBase(
      canvas,
      size,
      highlight: const Color(0xFF288E89),
      mid: const Color(0xFF105456),
      edge: const Color(0xFF07282C),
    );

    const barHeights = [0.24, 0.46, 0.62, 0.40, 0.28];
    const peakRatios = [0.0, 0.0, 1.0, 0.72, 0.0];
    final barCount = barHeights.length;
    final barW = s * 0.095;
    final gap = s * 0.048;
    final totalW = barCount * barW + (barCount - 1) * gap;
    final startX = (s - totalW) / 2;
    final baseY = s * 0.50;

    // 底部精密暗银槽线
    final railRect = Rect.fromCenter(
      center: Offset(s * 0.5, s * 0.855),
      width: totalW + s * 0.06,
      height: s * 0.018,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(railRect, Radius.circular(s * 0.01)),
      Paint()..color = Colors.black.withValues(alpha: 0.36),
    );

    for (var i = 0; i < barCount; i++) {
      final h = s * barHeights[i];
      final x = startX + i * (barW + gap);
      final rect = Rect.fromCenter(
        center: Offset(x + barW / 2, baseY),
        width: barW,
        height: h,
      );
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(barW / 2));

      // 投影
      canvas.drawRRect(
        rrect.shift(Offset(s * 0.022, s * 0.045)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.36)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.04),
      );

      // 内发光青碧氛围
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = const Color(0xFF56F0DE).withValues(alpha: 0.22)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.045),
      );

      // 石英玻璃立柱本体
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [
              Color(0xFFF6FFFF),
              Color(0xFFB3F3EC),
              Color(0xFF4CC6BA),
              Color(0xFF1F7C76),
            ],
            stops: const [0.0, 0.30, 0.72, 1.0],
          ).createShader(rect),
      );

      // 顶端暖珊瑚峰值微灯点
      if (peakRatios[i] > 0) {
        final dotCenter = Offset(rect.center.dx, rect.top + barW * 0.52);
        canvas.drawCircle(
          dotCenter,
          barW * 0.36,
          Paint()
            ..color = const Color(0xFFFF6D4D).withValues(alpha: 0.55)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.02),
        );
        canvas.drawCircle(
          dotCenter,
          barW * 0.19,
          Paint()..color = const Color(0xFFFF8666),
        );
      }

      // 极细玻璃边缘高光
      canvas.drawRRect(
        rrect.deflate(s * 0.005),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.008
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.72),
              Colors.white.withValues(alpha: 0.06),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 设置：深邃石墨钛灰喷砂底面 + CNC 车削同心圆滚花机械旋钮 + 国际橙定位凹刻圆点
class _SettingsDialIconPainter extends CustomPainter {
  const _SettingsDialIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    _paintAnodizedBase(
      canvas,
      size,
      highlight: const Color(0xFF555A65),
      mid: const Color(0xFF2D3038),
      edge: const Color(0xFF15171C),
    );

    final center = Offset(s * 0.5, s * 0.5);
    final outerR = s * 0.315;

    // 外圈精密微雕刻度短线（无数字）
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 24; i++) {
      final a = -math.pi * 0.75 + i * (math.pi * 1.5 / 23);
      final isMajor = i % 4 == 0;
      tickPaint
        ..strokeWidth = s * (isMajor ? 0.011 : 0.006)
        ..color = i == 4
            ? const Color(0xFFFF6842)
            : Colors.white.withValues(alpha: isMajor ? 0.55 : 0.24);
      final r1 = outerR + s * 0.048;
      final r2 = r1 + s * (isMajor ? 0.042 : 0.026);
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * r1, center.dy + math.sin(a) * r1),
        Offset(center.dx + math.cos(a) * r2, center.dy + math.sin(a) * r2),
        tickPaint,
      );
    }

    // 旋钮立体接触投影
    canvas.drawCircle(
      center.translate(s * 0.032, s * 0.055),
      outerR * 1.02,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.58)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.055),
    );

    // 旋钮深色底槽环
    canvas.drawCircle(
      center,
      outerR + s * 0.016,
      Paint()..color = const Color(0xFF111317),
    );

    // CNC 滚花齿轮边沿（40 齿精细锯齿明暗）
    const teeth = 40;
    for (var i = 0; i < teeth; i++) {
      final a = i * (2 * math.pi / teeth);
      final lightFactor = (math.cos(a + math.pi * 0.75) + 1.0) / 2.0;
      final c = Color.lerp(
        const Color(0xFF424650),
        const Color(0xFFDDE1E9),
        lightFactor,
      )!;
      final p1 = Offset(
        center.dx + math.cos(a) * (outerR * 0.86),
        center.dy + math.sin(a) * (outerR * 0.86),
      );
      final p2 = Offset(
        center.dx + math.cos(a) * outerR,
        center.dy + math.sin(a) * outerR,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = c
          ..strokeWidth = s * 0.022
          ..strokeCap = StrokeCap.butt,
      );
    }

    // 旋钮外倒角金属环
    final capR = outerR * 0.85;
    final capRect = Rect.fromCircle(center: center, radius: capR);
    canvas.drawCircle(
      center,
      capR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [
            Color(0xFFF2F4F8),
            Color(0xFFA7ADB9),
            Color(0xFF565B66),
          ],
        ).createShader(capRect),
    );

    // 顶面同心圆车削拉丝铝盘（SweepGradient 金属蝴蝶反光）
    final innerR = capR * 0.90;
    final innerRect = Rect.fromCircle(center: center, radius: innerR);
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..shader = SweepGradient(
          colors: const [
            Color(0xFFC5CAD3),
            Color(0xFFEFF2F6),
            Color(0xFF9EA4B0),
            Color(0xFFECEFF4),
            Color(0xFF8C929E),
            Color(0xFFC5CAD3),
          ],
        ).createShader(innerRect),
    );

    // 同心车削微纹
    final lathePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.004;
    for (var frac = 0.22; frac < 0.96; frac += 0.085) {
      lathePaint.color = Colors.black.withValues(alpha: 0.08);
      canvas.drawCircle(center, innerR * frac, lathePaint);
    }

    // 国际橙色凹刻定位圆点（指向左上 10 点半方向）
    final dotAngle = -math.pi * 0.72;
    final dotPos = Offset(
      center.dx + math.cos(dotAngle) * (innerR * 0.62),
      center.dy + math.sin(dotAngle) * (innerR * 0.62),
    );
    canvas.drawCircle(
      dotPos,
      s * 0.042,
      Paint()
        ..color = const Color(0xFFFF5630).withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.015),
    );
    canvas.drawCircle(
      dotPos,
      s * 0.029,
      Paint()..color = const Color(0xFFFF5630),
    );
    canvas.drawCircle(
      dotPos.translate(-s * 0.006, -s * 0.006),
      s * 0.010,
      Paint()..color = const Color(0xFFFFA087),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FallbackMusicVinylPainter extends CustomPainter {
  const _FallbackMusicVinylPainter();

  @override
  void paint(Canvas canvas, Size size) {
    _paintAnodizedBase(
      canvas,
      size,
      highlight: const Color(0xFFA83A47),
      mid: const Color(0xFF6B1E2A),
      edge: const Color(0xFF340D14),
    );
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(c, size.width * 0.30, Paint()..color = const Color(0xFF141519));
    canvas.drawCircle(c, size.width * 0.08, Paint()..color = const Color(0xFFD9DCE2));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FallbackAlbumFlowPainter extends CustomPainter {
  const _FallbackAlbumFlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    _paintAnodizedBase(
      canvas,
      size,
      highlight: const Color(0xFF285086),
      mid: const Color(0xFF162D52),
      edge: const Color(0xFF0A162B),
    );
    final s = size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.5), width: s * 0.42, height: s * 0.42),
        Radius.circular(s * 0.03),
      ),
      Paint()..color = const Color(0xFFE8A44F),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
