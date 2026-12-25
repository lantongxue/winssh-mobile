import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../security/app_lock_models.dart';
import '../../security/biometric_auth.dart';
import '../../state/app_lock_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/field.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/sheet.dart';
import '../../ui/surface.dart';
import '../../ui/tokens.dart';
import 'pattern_lock_pad.dart';
import 'pin_lock_pad.dart';

/// 根据设备支持的生物识别类型生成人性化按钮/选项文案。
String biometricMethodLabel(BiometricAvailability availability) {
  if (availability.hasFace && !availability.hasFingerprint) {
    return 'lock.biometricFaceId'.tr;
  }
  if (availability.hasFingerprint && !availability.hasFace) {
    return 'lock.biometricFingerprint'.tr;
  }
  return 'lock.biometricGeneric'.tr;
}

/// 密码类型短文案。
String lockTypeLabel(AppLockType type) => switch (type) {
  AppLockType.pin6 => 'lock.typePin6'.tr,
  AppLockType.pattern => 'lock.typePattern'.tr,
  AppLockType.custom => 'lock.typeCustom'.tr,
};

/// 启动密码验证视图：供全屏锁屏门禁与设置页内修改/关闭前身份校验共用。
class AppLockVerifyView extends StatefulWidget {
  const AppLockVerifyView({
    super.key,
    required this.controller,
    required this.unlockApp,
    this.title,
    this.subtitle,
    this.showBrandHeader = true,
    this.compact = false,
    this.onVerified,
  });

  final AppLockController controller;

  /// true 表示用于解除全屏应用锁；false 表示设置页修改/关闭前的身份校验。
  final bool unlockApp;
  final String? title;
  final String? subtitle;
  final bool showBrandHeader;
  final bool compact;
  final VoidCallback? onVerified;

  @override
  State<AppLockVerifyView> createState() => _AppLockVerifyViewState();
}

class _AppLockVerifyViewState extends State<AppLockVerifyView> {
  final TextEditingController _customCtrl = TextEditingController();
  final FocusNode _keyboardFocusNode = FocusNode();

  String _pin = '';
  String? _statusError;
  bool _isErrorFlash = false;
  int _shakeEpoch = 0;
  int _patternClearEpoch = 0;
  bool _submitting = false;
  Timer? _flashTimer;

  @override
  void dispose() {
    _flashTimer?.cancel();
    _customCtrl.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _clearFlashSoon({bool clearPin = false, bool clearPattern = false}) {
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      setState(() {
        _isErrorFlash = false;
        if (clearPin) _pin = '';
        if (clearPattern) _patternClearEpoch++;
      });
    });
  }

  Future<void> _submitSecret(
    String secret, {
    bool isPin = false,
    bool isPattern = false,
  }) async {
    if (_submitting) return;
    _submitting = true;
    try {
      final result = await widget.controller.verifySecret(
        secret,
        unlockApp: widget.unlockApp,
      );
      if (!mounted) return;
      switch (result.status) {
        case AppLockVerifyStatus.success:
          _flashTimer?.cancel();
          setState(() {
            _statusError = null;
            _isErrorFlash = false;
            _pin = '';
          });
          _customCtrl.clear();
          widget.onVerified?.call();
          return;
        case AppLockVerifyStatus.invalidInput:
          HapticFeedback.vibrate();
          setState(() {
            _isErrorFlash = true;
            _shakeEpoch++;
            _statusError = _validationMessage(result.validationError);
          });
          if (isPattern) _clearFlashSoon(clearPattern: true);
          if (isPin) _clearFlashSoon(clearPin: true);
          return;
        case AppLockVerifyStatus.wrongSecret:
          HapticFeedback.heavyImpact();
          setState(() {
            _isErrorFlash = true;
            _shakeEpoch++;
            _statusError = result.remainingAttempts > 0
                ? 'lock.wrongAttemptsLeft'.trParams({
                    'n': '${result.remainingAttempts}',
                  })
                : 'lock.wrongSecret'.tr;
          });
          if (isPin) _clearFlashSoon(clearPin: true);
          if (isPattern) _clearFlashSoon(clearPattern: true);
          if (!isPin && !isPattern) _customCtrl.clear();
          return;
        case AppLockVerifyStatus.lockedOut:
          HapticFeedback.heavyImpact();
          setState(() {
            _isErrorFlash = true;
            _statusError = null;
            _pin = '';
          });
          _customCtrl.clear();
          if (isPattern) _patternClearEpoch++;
          return;
      }
    } finally {
      _submitting = false;
    }
  }

  String _validationMessage(SecretValidationError? error) => switch (error) {
    SecretValidationError.pinNotSixDigits => 'lock.errPinLength'.tr,
    SecretValidationError.patternTooShort => 'lock.errPatternShort'.tr,
    SecretValidationError.patternInvalid => 'lock.errPatternShort'.tr,
    SecretValidationError.customEmpty => 'lock.errPasswordEmpty'.tr,
    SecretValidationError.customTooShort => 'lock.errPasswordShort'.tr,
    SecretValidationError.customTooLong => 'lock.errPasswordLong'.tr,
    null => 'lock.wrongSecret'.tr,
  };

  void _onPinDigit(String digit) {
    if (_submitting || widget.controller.isLockedOut) return;
    if (_pin.length >= AppLockPolicy.pinLength) return;
    _flashTimer?.cancel();
    setState(() {
      _isErrorFlash = false;
      _statusError = null;
      _pin += digit;
    });
    if (_pin.length == AppLockPolicy.pinLength) {
      final candidate = _pin;
      unawaited(_submitSecret(candidate, isPin: true));
    }
  }

  void _onPinBackspace() {
    if (_submitting || _pin.isEmpty) return;
    setState(() {
      _isErrorFlash = false;
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  Future<void> _triggerBiometric() async {
    if (widget.controller.isLockedOut) return;
    final avail = widget.controller.biometricAvailability.value;
    final method = biometricMethodLabel(avail);
    final res = await widget.controller.authenticateWithBiometrics(
      title: 'lock.biometricPromptTitle'.tr,
      subtitle: 'lock.biometricPromptSubtitle'.trParams({'method': method}),
      cancelLabel: 'lock.usePassword'.tr,
      unlockApp: widget.unlockApp,
    );
    if (!mounted) return;
    if (res.isSuccess) {
      setState(() {
        _statusError = null;
        _isErrorFlash = false;
        _pin = '';
      });
      widget.onVerified?.call();
      return;
    }
    if (res.status == BiometricAuthStatus.canceled) {
      return;
    }
    if (widget.controller.isLockedOut) {
      setState(() => _statusError = null);
      return;
    }
    setState(() {
      _statusError = switch (res.status) {
        BiometricAuthStatus.failed => 'lock.biometricFailed'.tr,
        BiometricAuthStatus.lockout => 'lock.biometricSystemLockout'.tr,
        BiometricAuthStatus.notEnrolled => 'lock.biometricNotEnrolled'.tr,
        BiometricAuthStatus.notAvailable => 'lock.biometricUnavailable'.tr,
        _ => res.message?.trim().isNotEmpty == true
            ? res.message!.trim()
            : 'lock.biometricFailed'.tr,
      };
    });
  }

  KeyEventResult _handlePinKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (widget.controller.lockType.value != AppLockType.pin6) {
      return KeyEventResult.ignored;
    }
    if (widget.controller.isLockedOut) return KeyEventResult.ignored;
    final ch = event.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
      _onPinDigit(ch);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onPinBackspace();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _modePrompt(AppLockType type) => switch (type) {
    AppLockType.pin6 => 'lock.enterPin'.tr,
    AppLockType.pattern => 'lock.drawPattern'.tr,
    AppLockType.custom => 'lock.enterPassword'.tr,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ctrl = widget.controller;

    return Obx(() {
      final type = ctrl.lockType.value;
      final remaining = ctrl.lockoutRemaining.value;
      final until = ctrl.lockedUntil.value;
      final lockedOut = until != null && remaining > Duration.zero;
      final failures = ctrl.failedAttempts.value;
      final canBio = ctrl.canUseBiometrics;
      final bioAvail = ctrl.biometricAvailability.value;
      final bioLabel = biometricMethodLabel(bioAvail);

      final headerTitle = widget.title ?? 'WinSSH';
      final headerSubtitle = lockedOut
          ? 'lock.lockedOutTitle'.tr
          : (widget.subtitle ?? _modePrompt(type));

      return Focus(
        focusNode: _keyboardFocusNode,
        autofocus: type == AppLockType.pin6 && !lockedOut,
        onKeyEvent: _handlePinKeyEvent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.showBrandHeader) ...[
                _HeaderBadge(lockedOut: lockedOut),
                const SizedBox(height: AppSpacing.md),
                Text(
                  headerTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                headerSubtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: lockedOut ? t.destructive : t.mutedForeground,
                  fontWeight: lockedOut ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (lockedOut)
                _LockoutCard(
                  remaining: remaining,
                  lockedUntil: until,
                  failedAttempts: failures,
                )
              else ...[
                // 错误 / 剩余尝试次数提示
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 24),
                  child: _buildStatusFeedback(context, failures),
                ),
                SizedBox(height: widget.compact ? 12 : 18),
                switch (type) {
                  AppLockType.pin6 => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PinDotsIndicator(
                        filledCount: _pin.length,
                        error: _isErrorFlash,
                        shakeEpoch: _shakeEpoch,
                      ),
                      SizedBox(height: widget.compact ? 22 : 28),
                      PinKeypad(
                        keySize: widget.compact ? 58 : 66,
                        enabled: !_submitting,
                        canBackspace: _pin.isNotEmpty,
                        backspaceLabel: 'lock.backspace'.tr,
                        biometricLabel: 'lock.unlockWith'.trParams({
                          'method': bioLabel,
                        }),
                        onDigit: _onPinDigit,
                        onBackspace: _onPinBackspace,
                        onBiometric: canBio ? _triggerBiometric : null,
                      ),
                    ],
                  ),
                  AppLockType.pattern => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PatternLockPad(
                        size: widget.compact ? 236 : 264,
                        enabled: !_submitting,
                        showTrail: ctrl.showPatternTrail.value,
                        error: _isErrorFlash,
                        clearEpoch: _patternClearEpoch,
                        onStart: () {
                          _flashTimer?.cancel();
                          if (_isErrorFlash || _statusError != null) {
                            setState(() {
                              _isErrorFlash = false;
                              _statusError = null;
                            });
                          }
                        },
                        onComplete: (nodes) {
                          final encoded = encodePatternNodes(nodes);
                          unawaited(_submitSecret(encoded, isPattern: true));
                        },
                      ),
                      if (canBio) ...[
                        const SizedBox(height: AppSpacing.lg),
                        AppButton(
                          label: 'lock.unlockWith'.trParams({
                            'method': bioLabel,
                          }),
                          icon: AppIcons.biometric,
                          variant: AppButtonVariant.secondary,
                          loading: ctrl.biometricAuthenticating.value,
                          onPressed: _triggerBiometric,
                        ),
                      ],
                    ],
                  ),
                  AppLockType.custom => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppTextField(
                        controller: _customCtrl,
                        hint: 'lock.passwordHint'.tr,
                        secure: true,
                        autofocus: true,
                        enabled: !_submitting,
                        onChanged: (_) {
                          if (_statusError != null || _isErrorFlash) {
                            setState(() {
                              _statusError = null;
                              _isErrorFlash = false;
                            });
                          }
                        },
                        onSubmitted: (v) => unawaited(_submitSecret(v)),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                        label: widget.unlockApp
                            ? 'lock.unlockAction'.tr
                            : 'lock.verifyAction'.tr,
                        expanded: true,
                        loading: _submitting,
                        onPressed: () =>
                            unawaited(_submitSecret(_customCtrl.text)),
                      ),
                      if (canBio) ...[
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                          label: 'lock.unlockWith'.trParams({
                            'method': bioLabel,
                          }),
                          icon: AppIcons.biometric,
                          variant: AppButtonVariant.secondary,
                          expanded: true,
                          loading: ctrl.biometricAuthenticating.value,
                          onPressed: _triggerBiometric,
                        ),
                      ],
                    ],
                  ),
                },
              ],
            ],
          ),
        ),
      );
    });
  }

  Widget _buildStatusFeedback(BuildContext context, int failures) {
    final t = context.tokens;
    if (_statusError != null) {
      return Center(
        child: Text(
          _statusError!,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: t.destructive,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }
    if (failures > 0) {
      final left = AppLockPolicy.remainingAttemptsBeforeLockout(failures);
      final msg = left > 0
          ? 'lock.attemptsRemainingHint'.trParams({'n': '$left'})
          : 'lock.nextFailCooldownHint'.trParams({
              'min':
                  '${AppLockPolicy.nextCooldownAfter(failures).inMinutes}',
            });
      return Center(
        child: AppBadge(
          label: msg,
          tone: left > 0 ? AppBadgeTone.warning : AppBadgeTone.destructive,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({required this.lockedOut});

  final bool lockedOut;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (lockedOut) {
      return AppIconTile(
        icon: AppIcons.lockFill,
        color: t.destructive,
        size: 56,
        radius: 16,
        iconSize: 26,
      );
    }
    return Container(
      width: 56,
      height: 56,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.cardBorder),
        boxShadow: t.cardShadow,
      ),
      child: SvgPicture.asset('assets/logo.svg'),
    );
  }
}

class _LockoutCard extends StatelessWidget {
  const _LockoutCard({
    required this.remaining,
    required this.lockedUntil,
    required this.failedAttempts,
  });

  final Duration remaining;
  final DateTime lockedUntil;
  final int failedAttempts;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final countdown = formatLockoutCountdown(remaining);
    final unlockTime = DateFormat('HH:mm').format(lockedUntil);
    final nextMin = AppLockPolicy.nextCooldownAfter(failedAttempts).inMinutes;

    return AppSurface(
      color: t.destructiveContainer,
      radius: AppRadius.lg,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppBadge(
            label: 'lock.failedCountBadge'.trParams({'n': '$failedAttempts'}),
            tone: AppBadgeTone.destructive,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            countdown,
            key: const ValueKey('lockout-countdown'),
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 34,
              fontWeight: FontWeight.w700,
              color: t.onDestructiveContainer,
              letterSpacing: 1.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'lock.lockedOutUntil'.trParams({'time': unlockTime}),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: t.onDestructiveContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'lock.lockedOutEscalationHint'.trParams({'min': '$nextMin'}),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: t.mutedForeground,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置页修改或关闭启动密码前的身份验证弹层；返回是否验证通过。
Future<bool> showAppLockVerifySheet(
  BuildContext context, {
  required AppLockController controller,
  required String title,
  String? subtitle,
}) async {
  final t = context.tokens;
  final result = await showAppSheet<bool>(
    context,
    title: title,
    leading: AppIconTile(icon: AppIcons.lockFill, color: t.primary),
    child: Builder(
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Center(
          child: AppLockVerifyView(
            controller: controller,
            unlockApp: false,
            subtitle: subtitle,
            showBrandHeader: false,
            compact: true,
            onVerified: () => Navigator.of(sheetCtx).pop(true),
          ),
        ),
      ),
    ),
  );
  return result == true;
}
