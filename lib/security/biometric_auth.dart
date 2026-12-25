/// 生物识别原生桥接（指纹 / Face ID / 虹膜）。
///
/// 通道名 `net.winssh.app/biometric_auth`：
/// - Android：`BiometricAuthPlugin.kt`（BiometricPrompt / BiometricManager）；
/// - iOS：`BiometricAuthBridge.swift`（LocalAuthentication LAContext）；
/// - 桌面调试或测试环境：自动优雅回退为不可用，无需额外三方 pub 插件。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum BiometricKind { face, fingerprint, iris, other }

class BiometricAvailability {
  const BiometricAvailability({
    required this.supported,
    required this.enrolled,
    this.kinds = const [],
  });

  static const BiometricAvailability unavailable = BiometricAvailability(
    supported: false,
    enrolled: false,
  );

  /// 设备是否具备生物识别硬件。
  final bool supported;

  /// 系统是否已录入可用生物特征。
  final bool enrolled;

  /// 设备支持的生物识别类型列表（如 face / fingerprint）。
  final List<BiometricKind> kinds;

  bool get canAuthenticate => supported && enrolled;
  bool get hasFace => kinds.contains(BiometricKind.face);
  bool get hasFingerprint => kinds.contains(BiometricKind.fingerprint);
}

enum BiometricAuthStatus {
  /// 生物识别验证成功。
  success,

  /// 用户主动取消或点击改用密码（不计入失败次数）。
  canceled,

  /// 生物特征未匹配。
  failed,

  /// 系统生物识别已进入 OS 级临时或永久锁定。
  lockout,

  /// 设备不支持生物识别。
  notAvailable,

  /// 设备未录入生物特征。
  notEnrolled,

  /// 其他系统错误。
  error,
}

class BiometricAuthResult {
  const BiometricAuthResult(this.status, {this.message});

  final BiometricAuthStatus status;
  final String? message;

  bool get isSuccess => status == BiometricAuthStatus.success;
}

/// 生物识别桥接抽象（便于单测与组件测试注入桩实现）。
abstract interface class BiometricAuthBridge {
  Future<BiometricAvailability> checkAvailability();

  Future<BiometricAuthResult> authenticate({
    required String title,
    required String subtitle,
    required String cancelLabel,
  });
}

class MethodChannelBiometricAuthBridge implements BiometricAuthBridge {
  const MethodChannelBiometricAuthBridge({
    this._channel = const MethodChannel(channelName),
  });

  static const String channelName = 'net.winssh.app/biometric_auth';

  final MethodChannel _channel;

  @override
  Future<BiometricAvailability> checkAvailability() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return BiometricAvailability.unavailable;
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'checkAvailability',
      );
      if (raw == null) return BiometricAvailability.unavailable;
      final supported = raw['supported'] == true;
      final enrolled = raw['enrolled'] == true;
      final rawKinds = raw['kinds'] as List<dynamic>? ?? const [];
      final kinds = <BiometricKind>[];
      for (final item in rawKinds) {
        final kind = switch ('$item'.toLowerCase()) {
          'face' => BiometricKind.face,
          'fingerprint' => BiometricKind.fingerprint,
          'iris' => BiometricKind.iris,
          _ => BiometricKind.other,
        };
        if (!kinds.contains(kind)) kinds.add(kind);
      }
      return BiometricAvailability(
        supported: supported,
        enrolled: enrolled,
        kinds: kinds,
      );
    } on MissingPluginException {
      return BiometricAvailability.unavailable;
    } on PlatformException {
      return BiometricAvailability.unavailable;
    }
  }

  @override
  Future<BiometricAuthResult> authenticate({
    required String title,
    required String subtitle,
    required String cancelLabel,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return const BiometricAuthResult(BiometricAuthStatus.notAvailable);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'authenticate',
        {
          'title': title,
          'subtitle': subtitle,
          'cancelLabel': cancelLabel,
        },
      );
      final statusRaw = (raw?['status'] as String? ?? '').trim().toLowerCase();
      final message = raw?['message'] as String?;
      final status = switch (statusRaw) {
        'success' => BiometricAuthStatus.success,
        'canceled' => BiometricAuthStatus.canceled,
        'failed' => BiometricAuthStatus.failed,
        'lockout' => BiometricAuthStatus.lockout,
        'not_available' => BiometricAuthStatus.notAvailable,
        'not_enrolled' => BiometricAuthStatus.notEnrolled,
        _ => BiometricAuthStatus.error,
      };
      return BiometricAuthResult(status, message: message);
    } on MissingPluginException {
      return const BiometricAuthResult(BiometricAuthStatus.notAvailable);
    } on PlatformException catch (e) {
      return BiometricAuthResult(
        BiometricAuthStatus.error,
        message: e.message ?? e.code,
      );
    }
  }
}
