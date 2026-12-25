import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/style.dart';
import '../../ui/tokens.dart';

/// 6 位 PIN 码圆点指示器（支持填充弹跳与错误水平晃动动效，遵循 reduceMotion）。
class PinDotsIndicator extends StatefulWidget {
  const PinDotsIndicator({
    super.key,
    required this.filledCount,
    this.length = 6,
    this.error = false,
    this.shakeEpoch = 0,
  });

  final int filledCount;
  final int length;
  final bool error;
  final int shakeEpoch;

  @override
  State<PinDotsIndicator> createState() => _PinDotsIndicatorState();
}

class _PinDotsIndicatorState extends State<PinDotsIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void didUpdateWidget(covariant PinDotsIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shakeEpoch != widget.shakeEpoch) {
      final duration = AppMotion.of(context, const Duration(milliseconds: 360));
      if (duration > Duration.zero) {
        _shakeCtrl.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fillDuration = AppMotion.of(context, AppMotion.fast);

    return AnimatedBuilder(
      animation: _shakeCtrl,
      builder: (context, child) {
        final v = _shakeCtrl.value;
        final dx = _shakeCtrl.isAnimating
            ? math.sin(v * math.pi * 5) * (1 - v) * 10
            : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            AnimatedContainer(
              duration: fillDuration,
              curve: Curves.easeOutCubic,
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < widget.filledCount
                    ? (widget.error ? t.destructive : t.primary)
                    : Colors.transparent,
                border: Border.all(
                  width: 1.75,
                  color: widget.error
                      ? t.destructive
                      : (i < widget.filledCount ? t.primary : t.input),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 跨平台一致的自绘 3×4 数字键盘（1–9 / 生物识别或空位 / 0 / 退格）。
class PinKeypad extends StatelessWidget {
  const PinKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    this.onBiometric,
    this.biometricIcon = AppIcons.biometric,
    this.biometricLabel,
    this.backspaceLabel,
    this.enabled = true,
    this.canBackspace = true,
    this.keySize = 66,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;
  final String biometricIcon;
  final String? biometricLabel;
  final String? backspaceLabel;
  final bool enabled;
  final bool canBackspace;
  final double keySize;

  @override
  Widget build(BuildContext context) {
    const gap = 16.0;
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: gap),
                _PinDigitKey(
                  digit: rows[r][c],
                  size: keySize,
                  enabled: enabled,
                  onPressed: () => onDigit(rows[r][c]),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onBiometric != null)
              _PinActionKey(
                key: const ValueKey('pin-key-biometric'),
                icon: biometricIcon,
                semanticLabel: biometricLabel ?? 'Biometric unlock',
                size: keySize,
                enabled: enabled,
                highlight: true,
                onPressed: onBiometric!,
              )
            else
              SizedBox(width: keySize, height: keySize),
            const SizedBox(width: gap),
            _PinDigitKey(
              digit: '0',
              size: keySize,
              enabled: enabled,
              onPressed: () => onDigit('0'),
            ),
            const SizedBox(width: gap),
            _PinActionKey(
              key: const ValueKey('pin-key-backspace'),
              icon: AppIcons.backspace,
              semanticLabel: backspaceLabel ?? 'Delete',
              size: keySize,
              enabled: enabled && canBackspace,
              onPressed: onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

class _PinDigitKey extends StatelessWidget {
  const _PinDigitKey({
    required this.digit,
    required this.size,
    required this.enabled,
    required this.onPressed,
  });

  final String digit;
  final double size;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isMiuix = AppStyle.isMiuix(context);
    final isForui = AppStyle.isForui(context);

    final ShapeBorder shape = isMiuix
        ? MiuixSquircleBorder(cornerRadius: size * 0.36)
        : CircleBorder(
            side: BorderSide(
              color: isForui ? t.border : t.cardBorder,
              width: 1,
            ),
          );

    return Semantics(
      button: true,
      enabled: enabled,
      label: digit,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            key: ValueKey('pin-key-$digit'),
            color: t.card,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: shape,
              splashColor: t.primary.withValues(alpha: 0.14),
              highlightColor: t.well,
              onTap: enabled
                  ? () {
                      HapticFeedback.lightImpact();
                      onPressed();
                    }
                  : null,
              child: Center(
                child: Text(
                  digit,
                  style: TextStyle(
                    fontSize: size * 0.38,
                    fontWeight: FontWeight.w500,
                    color: t.foreground,
                    height: 1.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinActionKey extends StatelessWidget {
  const _PinActionKey({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.size,
    required this.enabled,
    required this.onPressed,
    this.highlight = false,
  });

  final String icon;
  final String semanticLabel;
  final double size;
  final bool enabled;
  final VoidCallback onPressed;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isMiuix = AppStyle.isMiuix(context);
    final ShapeBorder shape = isMiuix
        ? MiuixSquircleBorder(cornerRadius: size * 0.36)
        : const CircleBorder();

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: SizedBox(
          width: size,
          height: size,
          child: Material(
            color: highlight ? t.primaryContainer : Colors.transparent,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: shape,
              onTap: enabled
                  ? () {
                      HapticFeedback.lightImpact();
                      onPressed();
                    }
                  : null,
              child: Center(
                child: AppIcon(
                  icon,
                  size: 22,
                  color: highlight ? t.onPrimaryContainer : t.foreground,
                  preserveColor: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
