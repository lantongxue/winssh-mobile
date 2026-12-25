import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../security/app_lock_models.dart';
import '../../state/app_lock_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/field.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import 'app_lock_verify_view.dart';
import 'pattern_lock_pad.dart';
import 'pin_lock_pad.dart';

/// 启动密码设置 / 更改页面：支持 6 位 PIN 码、3×3 图案与自定义密码两步确认。
class AppLockSetupPage extends StatefulWidget {
  const AppLockSetupPage({super.key});

  @override
  State<AppLockSetupPage> createState() => _AppLockSetupPageState();
}

class _AppLockSetupPageState extends State<AppLockSetupPage> {
  late final AppLockController _ctrl;
  late AppLockType _type;
  late bool _isChange;

  final TextEditingController _customCtrl = TextEditingController();
  final FocusNode _keyboardFocusNode = FocusNode();

  String? _firstSecret;
  String _pinDraft = '';
  String? _error;
  bool _isErrorFlash = false;
  int _shakeEpoch = 0;
  int _patternClearEpoch = 0;
  bool _saving = false;
  Timer? _flashTimer;

  bool get _isConfirmStep => _firstSecret != null;

  @override
  void initState() {
    super.initState();
    _ctrl = Get.find<AppLockController>();
    final args = Get.arguments;
    if (args is Map) {
      _type = args['initialType'] is AppLockType
          ? args['initialType'] as AppLockType
          : _ctrl.lockType.value;
      _isChange = args['isChange'] == true;
    } else {
      _type = _ctrl.enabled.value ? _ctrl.lockType.value : AppLockType.pin6;
      _isChange = _ctrl.enabled.value;
    }
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _customCtrl.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _selectType(AppLockType next) {
    if (next == _type || _saving) return;
    _flashTimer?.cancel();
    setState(() {
      _type = next;
      _firstSecret = null;
      _pinDraft = '';
      _customCtrl.clear();
      _error = null;
      _isErrorFlash = false;
      _patternClearEpoch++;
    });
  }

  void _restartFromStep1() {
    if (_saving) return;
    _flashTimer?.cancel();
    setState(() {
      _firstSecret = null;
      _pinDraft = '';
      _customCtrl.clear();
      _error = null;
      _isErrorFlash = false;
      _patternClearEpoch++;
    });
  }

  void _flashError(
    String message, {
    bool clearPin = false,
    bool clearPattern = false,
  }) {
    HapticFeedback.heavyImpact();
    setState(() {
      _error = message;
      _isErrorFlash = true;
      _shakeEpoch++;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      setState(() {
        _isErrorFlash = false;
        if (clearPin) _pinDraft = '';
        if (clearPattern) _patternClearEpoch++;
      });
    });
  }

  Future<void> _handleCandidate(
    String candidate, {
    bool isPin = false,
    bool isPattern = false,
  }) async {
    if (_saving) return;
    final validation = validateAppLockSecret(_type, candidate);
    if (validation != null) {
      _flashError(
        _validationMessage(validation),
        clearPin: isPin,
        clearPattern: isPattern,
      );
      return;
    }

    if (!_isConfirmStep) {
      setState(() {
        _firstSecret = candidate;
        _pinDraft = '';
        _customCtrl.clear();
        _error = null;
        _isErrorFlash = false;
        if (isPattern) _patternClearEpoch++;
      });
      return;
    }

    if (candidate != _firstSecret) {
      _flashError(
        _mismatchMessage(_type),
        clearPin: isPin,
        clearPattern: isPattern,
      );
      if (!isPin && !isPattern) {
        _customCtrl.clear();
      }
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _ctrl.configureLock(type: _type, secret: candidate);
      if (!mounted) return;
      // 首次启用启动密码且设备支持生物识别时，提供一键开启快捷入口。
      if (!_isChange &&
          !_ctrl.biometricEnabled.value &&
          _ctrl.biometricAvailability.value.canAuthenticate) {
        final method = biometricMethodLabel(_ctrl.biometricAvailability.value);
        final enableBio = await showAppConfirm(
          context,
          title: 'lock.enableBiometricPromptTitle'.trParams({'method': method}),
          message: 'lock.enableBiometricPromptMessage'.trParams({
            'method': method,
          }),
          confirmLabel: 'lock.enableBiometricConfirm'.tr,
          cancelLabel: 'lock.enableBiometricLater'.tr,
        );
        if (enableBio && mounted) {
          final auth = await _ctrl.authenticateWithBiometrics(
            title: 'lock.biometricPromptTitle'.tr,
            subtitle: 'lock.biometricSetupSubtitle'.trParams({
              'method': method,
            }),
            cancelLabel: 'common.cancel'.tr,
            unlockApp: false,
            countFailure: false,
          );
          if (auth.isSuccess) {
            await _ctrl.setBiometricEnabled(true);
          }
        }
      }
      if (!mounted) return;
      AppToast.success(
        _isChange ? 'lock.passwordChanged'.tr : 'lock.passwordEnabled'.tr,
      );
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _onPinDigit(String digit) {
    if (_saving || _pinDraft.length >= AppLockPolicy.pinLength) return;
    _flashTimer?.cancel();
    setState(() {
      _error = null;
      _isErrorFlash = false;
      _pinDraft += digit;
    });
    if (_pinDraft.length == AppLockPolicy.pinLength) {
      final candidate = _pinDraft;
      unawaited(_handleCandidate(candidate, isPin: true));
    }
  }

  void _onPinBackspace() {
    if (_saving || _pinDraft.isEmpty) return;
    setState(() {
      _error = null;
      _isErrorFlash = false;
      _pinDraft = _pinDraft.substring(0, _pinDraft.length - 1);
    });
  }

  KeyEventResult _handlePinKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _type != AppLockType.pin6 || _saving) {
      return KeyEventResult.ignored;
    }
    final ch = event.character;
    if (ch != null &&
        ch.length == 1 &&
        ch.codeUnitAt(0) >= 48 &&
        ch.codeUnitAt(0) <= 57) {
      _onPinDigit(ch);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onPinBackspace();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _validationMessage(SecretValidationError err) => switch (err) {
    SecretValidationError.pinNotSixDigits => 'lock.errPinLength'.tr,
    SecretValidationError.patternTooShort => 'lock.errPatternShort'.tr,
    SecretValidationError.patternInvalid => 'lock.errPatternShort'.tr,
    SecretValidationError.customEmpty => 'lock.errPasswordEmpty'.tr,
    SecretValidationError.customTooShort => 'lock.errPasswordShort'.tr,
    SecretValidationError.customTooLong => 'lock.errPasswordLong'.tr,
  };

  String _mismatchMessage(AppLockType type) => switch (type) {
    AppLockType.pin6 => 'lock.errPinMismatch'.tr,
    AppLockType.pattern => 'lock.errPatternMismatch'.tr,
    AppLockType.custom => 'lock.errPasswordMismatch'.tr,
  };

  String _stepPrompt() {
    if (_isConfirmStep) {
      return switch (_type) {
        AppLockType.pin6 => 'lock.confirmPin'.tr,
        AppLockType.pattern => 'lock.confirmPattern'.tr,
        AppLockType.custom => 'lock.confirmPassword'.tr,
      };
    }
    return switch (_type) {
      AppLockType.pin6 => 'lock.setupPinPrompt'.tr,
      AppLockType.pattern => 'lock.setupPatternPrompt'.tr,
      AppLockType.custom => 'lock.setupCustomPrompt'.tr,
    };
  }

  String _typeIcon(AppLockType type) => switch (type) {
    AppLockType.pin6 => AppIcons.pinFill,
    AppLockType.pattern => AppIcons.patternFill,
    AppLockType.custom => AppIcons.lockFill,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return AppPage(
      title: _isChange ? 'lock.changeTitle'.tr : 'lock.setupTitle'.tr,
      showBack: true,
      bordered: true,
      body: Focus(
        focusNode: _keyboardFocusNode,
        autofocus: _type == AppLockType.pin6,
        onKeyEvent: _handlePinKeyEvent,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.xl,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (!_isConfirmStep) ...[
                    AppSegmentedControl<AppLockType>(
                      value: _type,
                      onChanged: _selectType,
                      segments: [
                        AppSegment(
                          value: AppLockType.pin6,
                          label: 'lock.typePin6Short'.tr,
                        ),
                        AppSegment(
                          value: AppLockType.pattern,
                          label: 'lock.typePatternShort'.tr,
                        ),
                        AppSegment(
                          value: AppLockType.custom,
                          label: 'lock.typeCustomShort'.tr,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                  AppIconTile(
                    icon: _typeIcon(_type),
                    color: _isErrorFlash ? t.destructive : t.primary,
                    size: 48,
                    radius: 14,
                    iconSize: 23,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _stepPrompt(),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 22),
                    child: _error != null
                        ? Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: t.destructive,
                                  fontWeight: FontWeight.w500,
                                ),
                          )
                        : Text(
                            _isConfirmStep
                                ? 'lock.stepConfirmHint'.tr
                                : 'lock.stepSetupHint'.tr,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: t.mutedForeground),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  switch (_type) {
                    AppLockType.pin6 => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PinDotsIndicator(
                          filledCount: _pinDraft.length,
                          error: _isErrorFlash,
                          shakeEpoch: _shakeEpoch,
                        ),
                        const SizedBox(height: 28),
                        PinKeypad(
                          enabled: !_saving,
                          canBackspace: _pinDraft.isNotEmpty,
                          backspaceLabel: 'lock.backspace'.tr,
                          onDigit: _onPinDigit,
                          onBackspace: _onPinBackspace,
                        ),
                      ],
                    ),
                    AppLockType.pattern => PatternLockPad(
                      enabled: !_saving,
                      showTrail: true,
                      error: _isErrorFlash,
                      clearEpoch: _patternClearEpoch,
                      onStart: () {
                        _flashTimer?.cancel();
                        if (_error != null || _isErrorFlash) {
                          setState(() {
                            _error = null;
                            _isErrorFlash = false;
                          });
                        }
                      },
                      onComplete: (nodes) {
                        unawaited(
                          _handleCandidate(
                            encodePatternNodes(nodes),
                            isPattern: true,
                          ),
                        );
                      },
                    ),
                    AppLockType.custom => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppTextField(
                          controller: _customCtrl,
                          hint: _isConfirmStep
                              ? 'lock.confirmPasswordHint'.tr
                              : 'lock.customPasswordHint'.tr,
                          secure: true,
                          autofocus: true,
                          enabled: !_saving,
                          onChanged: (_) {
                            if (_error != null || _isErrorFlash) {
                              setState(() {
                                _error = null;
                                _isErrorFlash = false;
                              });
                            }
                          },
                          onSubmitted: (v) => unawaited(_handleCandidate(v)),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppButton(
                          label: _isConfirmStep
                              ? 'lock.finishSetup'.tr
                              : 'lock.nextStep'.tr,
                          expanded: true,
                          loading: _saving,
                          onPressed: () =>
                              unawaited(_handleCandidate(_customCtrl.text)),
                        ),
                      ],
                    ),
                  },
                  if (_isConfirmStep) ...[
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      label: 'lock.resetDraft'.tr,
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.sm,
                      onPressed: _restartFromStep1,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
