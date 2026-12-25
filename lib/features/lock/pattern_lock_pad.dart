import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../security/app_lock_models.dart';
import '../../ui/tokens.dart';

/// 3×3 图案锁手势绘制板（双端一致自绘，支持中点自动补齐与隐藏轨迹隐私模式）。
class PatternLockPad extends StatefulWidget {
  const PatternLockPad({
    super.key,
    required this.onComplete,
    this.onStart,
    this.enabled = true,
    this.showTrail = true,
    this.error = false,
    this.clearEpoch = 0,
    this.size = 264,
  });

  final ValueChanged<List<int>> onComplete;
  final VoidCallback? onStart;
  final bool enabled;
  final bool showTrail;
  final bool error;

  /// 递增时清空当前残留轨迹（供错误态短暂展示后重置）。
  final int clearEpoch;
  final double size;

  @override
  State<PatternLockPad> createState() => _PatternLockPadState();
}

class _PatternLockPadState extends State<PatternLockPad> {
  final List<int> _nodes = [];
  Offset? _pointer;
  bool _dragging = false;

  @override
  void didUpdateWidget(covariant PatternLockPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clearEpoch != widget.clearEpoch && !_dragging) {
      _nodes.clear();
      _pointer = null;
    }
    if (!widget.enabled && oldWidget.enabled) {
      _dragging = false;
      _nodes.clear();
      _pointer = null;
    }
  }

  List<Offset> _nodeCenters(double side) {
    final cell = side / 3;
    return List<Offset>.generate(9, (index) {
      final row = index ~/ 3;
      final col = index % 3;
      return Offset(col * cell + cell / 2, row * cell + cell / 2);
    });
  }

  int? _hitTestNode(Offset localPos, double side) {
    final centers = _nodeCenters(side);
    final hitRadius = (side / 3) * 0.34;
    for (var i = 0; i < centers.length; i++) {
      if ((localPos - centers[i]).distance <= hitRadius) {
        return i;
      }
    }
    return null;
  }

  void _appendNodeIfNeeded(Offset localPos, double side) {
    final hit = _hitTestNode(localPos, side);
    if (hit == null || _nodes.contains(hit)) return;
    if (_nodes.isNotEmpty) {
      final mid = resolvePatternIntermediateNode(_nodes.last, hit);
      if (mid != null && !_nodes.contains(mid)) {
        _nodes.add(mid);
      }
    }
    _nodes.add(hit);
    HapticFeedback.selectionClick();
  }

  void _handleStart(Offset localPos, double side) {
    if (!widget.enabled) return;
    widget.onStart?.call();
    setState(() {
      _dragging = true;
      _nodes.clear();
      _pointer = localPos;
      _appendNodeIfNeeded(localPos, side);
    });
  }

  void _handleUpdate(Offset localPos, double side) {
    if (!widget.enabled || !_dragging) return;
    setState(() {
      _pointer = localPos;
      _appendNodeIfNeeded(localPos, side);
    });
  }

  void _handleEnd() {
    if (!_dragging) return;
    final completed = List<int>.of(_nodes);
    setState(() {
      _dragging = false;
      _pointer = null;
    });
    if (completed.isNotEmpty) {
      widget.onComplete(completed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final side = widget.size;
    final activeColor = widget.error ? t.destructive : t.primary;
    final visibleNodes = widget.showTrail || widget.error
        ? List<int>.of(_nodes)
        : const <int>[];
    final visiblePointer = widget.showTrail && _dragging ? _pointer : null;

    return Semantics(
      label: 'Pattern lock pad',
      enabled: widget.enabled,
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.45,
        child: SizedBox(
          width: side,
          height: side,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              _ImmediatePanGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _ImmediatePanGestureRecognizer
                  >(() => _ImmediatePanGestureRecognizer(), (instance) {
                    instance.onDown = (d) => _handleStart(d.localPosition, side);
                    instance.onStart = (d) {
                      if (!_dragging) _handleStart(d.localPosition, side);
                    };
                    instance.onUpdate = (d) =>
                        _handleUpdate(d.localPosition, side);
                    instance.onEnd = (_) => _handleEnd();
                    instance.onCancel = _handleEnd;
                  }),
            },
            child: CustomPaint(
              size: Size.square(side),
              painter: _PatternPainter(
                centers: _nodeCenters(side),
                nodes: visibleNodes,
                pointer: visiblePointer,
                activeColor: activeColor,
                idleDotColor: t.mutedForeground.withValues(alpha: 0.48),
                idleRingColor: t.border,
                ringFillColor: t.card,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 立即接管触摸竞争的平移识别器：防止九宫格内纵向滑动被外层滚动容器抢走。
class _ImmediatePanGestureRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _PatternPainter extends CustomPainter {
  const _PatternPainter({
    required this.centers,
    required this.nodes,
    required this.pointer,
    required this.activeColor,
    required this.idleDotColor,
    required this.idleRingColor,
    required this.ringFillColor,
  });

  final List<Offset> centers;
  final List<int> nodes;
  final Offset? pointer;
  final Color activeColor;
  final Color idleDotColor;
  final Color idleRingColor;
  final Color ringFillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 3;
    final outerRadius = math.min(26.0, cell * 0.30);
    final coreRadius = math.min(7.5, cell * 0.09);

    // 1. 连线轨迹（位于节点下方）
    if (nodes.isNotEmpty) {
      final linePaint = Paint()
        ..color = activeColor.withValues(alpha: 0.65)
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path();
      final first = centers[nodes.first];
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < nodes.length; i++) {
        final p = centers[nodes[i]];
        path.lineTo(p.dx, p.dy);
      }
      if (pointer != null) {
        path.lineTo(pointer!.dx, pointer!.dy);
      }
      canvas.drawPath(path, linePaint);
    }

    // 2. 九宫格节点
    final selectedSet = nodes.toSet();
    for (var i = 0; i < centers.length; i++) {
      final center = centers[i];
      final selected = selectedSet.contains(i);

      if (selected) {
        // 选中柔和光晕 + 实心描边环 + 实心核
        canvas.drawCircle(
          center,
          outerRadius,
          Paint()..color = activeColor.withValues(alpha: 0.14),
        );
        canvas.drawCircle(
          center,
          outerRadius,
          Paint()
            ..color = activeColor
            ..strokeWidth = 2.0
            ..style = PaintingStyle.stroke,
        );
        canvas.drawCircle(
          center,
          coreRadius + 1.5,
          Paint()..color = activeColor,
        );
      } else {
        // 空闲态：轻柔卡底 + 细腻边框环 + 中心点
        canvas.drawCircle(
          center,
          outerRadius * 0.78,
          Paint()..color = ringFillColor.withValues(alpha: 0.72),
        );
        canvas.drawCircle(
          center,
          outerRadius * 0.78,
          Paint()
            ..color = idleRingColor
            ..strokeWidth = 1.4
            ..style = PaintingStyle.stroke,
        );
        canvas.drawCircle(
          center,
          coreRadius * 0.75,
          Paint()..color = idleDotColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) {
    return oldDelegate.nodes.length != nodes.length ||
        oldDelegate.pointer != pointer ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.idleDotColor != idleDotColor ||
        oldDelegate.idleRingColor != idleRingColor ||
        !_listEquals(oldDelegate.nodes, nodes);
  }

  bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
