import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/tokens.dart';

/// 轻量自绘面积/折线图（纯 CustomPainter，零三方图表依赖，120Hz 流畅）。
///
/// 支持单通道（CPU / 内存 / RTT）与双通道（网络 In/Out、进程 CPU/MEM），
/// 以及手指水平滑动/按压查看历史采样点数值。
class MonitorAreaChart extends StatefulWidget {
  const MonitorAreaChart({
    super.key,
    required this.values,
    required this.color,
    this.secondaryValues,
    this.secondaryColor,
    this.height = 68,
    this.maxValue,
    this.minValue = 0,
    this.formatTooltip,
  });

  final List<double> values;
  final Color color;
  final List<double>? secondaryValues;
  final Color? secondaryColor;
  final double height;
  final double? maxValue;
  final double minValue;
  final String Function(double primary, double? secondary)? formatTooltip;

  @override
  State<MonitorAreaChart> createState() => _MonitorAreaChartState();
}

class _MonitorAreaChartState extends State<MonitorAreaChart> {
  int? _scrubIndex;

  void _updateScrub(double dx, double width) {
    final len = widget.values.length;
    if (len < 2 || width <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    final idx = (ratio * (len - 1)).round().clamp(0, len - 1);
    if (_scrubIndex != idx) {
      setState(() => _scrubIndex = idx);
    }
  }

  void _clearScrub() {
    if (_scrubIndex != null) {
      setState(() => _scrubIndex = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final idx = _scrubIndex;
    String? tipText;
    if (idx != null && idx >= 0 && idx < widget.values.length) {
      final v1 = widget.values[idx];
      final s2 = widget.secondaryValues;
      final v2 = (s2 != null && idx < s2.length) ? s2[idx] : null;
      tipText =
          widget.formatTooltip?.call(v1, v2) ??
          (v2 == null
              ? v1.toStringAsFixed(1)
              : '${v1.toStringAsFixed(1)} / ${v2.toStringAsFixed(1)}');
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => _updateScrub(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) =>
              _updateScrub(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) => _clearScrub(),
          onHorizontalDragCancel: _clearScrub,
          onLongPressStart: (d) => _updateScrub(d.localPosition.dx, width),
          onLongPressMoveUpdate: (d) =>
              _updateScrub(d.localPosition.dx, width),
          onLongPressEnd: (_) => _clearScrub(),
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _AreaChartPainter(
                      values: widget.values,
                      color: widget.color,
                      secondaryValues: widget.secondaryValues,
                      secondaryColor: widget.secondaryColor,
                      maxValue: widget.maxValue,
                      minValue: widget.minValue,
                      gridColor: t.foreground.withValues(alpha: 0.08),
                      scrubIndex: idx,
                      scrubLineColor: t.foreground.withValues(alpha: 0.28),
                    ),
                  ),
                ),
                if (tipText != null)
                  Positioned(
                    top: 2,
                    right: 4,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: t.recessed,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: t.border),
                        ),
                        child: Text(
                          tipText,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: t.foreground,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AreaChartPainter extends CustomPainter {
  const _AreaChartPainter({
    required this.values,
    required this.color,
    required this.gridColor,
    required this.scrubLineColor,
    this.secondaryValues,
    this.secondaryColor,
    this.maxValue,
    this.minValue = 0,
    this.scrubIndex,
  });

  final List<double> values;
  final Color color;
  final List<double>? secondaryValues;
  final Color? secondaryColor;
  final double? maxValue;
  final double minValue;
  final Color gridColor;
  final int? scrubIndex;
  final Color scrubLineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // 淡虚线中位参考线
    final midY = size.height * 0.5;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    const dashW = 4.0;
    const gapW = 4.0;
    for (double x = 0; x < size.width; x += dashW + gapW) {
      canvas.drawLine(
        Offset(x, midY),
        Offset(math.min(x + dashW, size.width), midY),
        gridPaint,
      );
    }

    if (values.isEmpty) return;

    var hi = maxValue ?? 0.0;
    if (maxValue == null) {
      for (final v in values) {
        if (v > hi) hi = v;
      }
      if (secondaryValues != null) {
        for (final v in secondaryValues!) {
          if (v > hi) hi = v;
        }
      }
      hi = math.max(hi * 1.15, minValue + 1.0);
    }
    final span = math.max(hi - minValue, 0.001);

    if (secondaryValues != null &&
        secondaryValues!.isNotEmpty &&
        secondaryColor != null) {
      _paintSeries(
        canvas,
        size,
        secondaryValues!,
        secondaryColor!,
        span,
        strokeWidth: 1.7,
        fillTopAlpha: 0.22,
      );
    }

    final pts = _paintSeries(
      canvas,
      size,
      values,
      color,
      span,
      strokeWidth: 2.0,
      fillTopAlpha: 0.32,
    );

    if (scrubIndex != null && scrubIndex! >= 0 && scrubIndex! < pts.length) {
      final p = pts[scrubIndex!];
      canvas.drawLine(
        Offset(p.dx, 2),
        Offset(p.dx, size.height),
        Paint()
          ..color = scrubLineColor
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, 4.0, Paint()..color = color);
    }
  }

  List<Offset> _paintSeries(
    Canvas canvas,
    Size size,
    List<double> data,
    Color strokeColor,
    double span, {
    required double strokeWidth,
    required double fillTopAlpha,
  }) {
    const padT = 5.0;
    const padB = 3.0;
    final usableH = math.max(size.height - padT - padB, 1.0);
    final pts = <Offset>[];
    for (var i = 0; i < data.length; i++) {
      final x = data.length == 1
          ? size.width
          : (i / (data.length - 1)) * size.width;
      final norm = ((data[i] - minValue) / span).clamp(0.0, 1.0);
      final y = padT + (1.0 - norm) * usableH;
      pts.add(Offset(x, y));
    }

    if (pts.length == 1) {
      canvas.drawCircle(pts.first, 3.0, Paint()..color = strokeColor);
      return pts;
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final mx = (prev.dx + curr.dx) * 0.5;
      final my = (prev.dy + curr.dy) * 0.5;
      linePath.quadraticBezierTo(prev.dx, prev.dy, mx, my);
    }
    linePath.lineTo(pts.last.dx, pts.last.dy);

    final areaPath = Path.from(linePath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          strokeColor.withValues(alpha: fillTopAlpha),
          strokeColor.withValues(alpha: 0.01),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(areaPath, fillPaint);

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    canvas.drawCircle(pts.last, 2.8, Paint()..color = strokeColor);
    return pts;
  }

  @override
  bool shouldRepaint(covariant _AreaChartPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.secondaryValues != secondaryValues ||
        oldDelegate.color != color ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.scrubIndex != scrubIndex ||
        oldDelegate.maxValue != maxValue ||
        oldDelegate.minValue != minValue;
  }
}

/// CPU 单核环形进度条（固定 44×44 + 核心编号，与桌面端每核环同口径）。
class MonitorCoreRing extends StatelessWidget {
  const MonitorCoreRing({
    super.key,
    required this.index,
    required this.percent,
    required this.color,
  });

  final int index;
  final double percent;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clamped = percent.clamp(0.0, 100.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(44, 44),
                painter: _RingPainter(
                  fraction: clamped / 100.0,
                  color: color,
                  trackColor: t.well,
                ),
              ),
              Text(
                '${clamped.round()}%',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: t.foreground,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'C$index',
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 9.5,
            color: t.mutedForeground,
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.2;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (fraction <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

/// 多段平滑进度条（内存组成、Swap、磁盘挂载点）。
class MonitorSegmentedBar extends StatelessWidget {
  const MonitorSegmentedBar({
    super.key,
    required this.segments,
    this.height = 7,
  });

  final List<({double fraction, Color color})> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: Container(
        height: height,
        width: double.infinity,
        color: t.well,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            var remaining = 1.0;
            final bars = <Widget>[];
            for (final seg in segments) {
              final f = seg.fraction.clamp(0.0, remaining);
              if (f <= 0) continue;
              remaining -= f;
              bars.add(
                AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.normal),
                  curve: AppMotion.curve,
                  width: maxW * f,
                  height: height,
                  color: seg.color,
                ),
              );
            }
            return Row(children: bars);
          },
        ),
      ),
    );
  }
}
