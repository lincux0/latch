import 'package:latch/core/security/biometric_authenticator.dart';
import 'package:local_auth/local_auth.dart';

abstract interface class WindowsHelloGateway {
  Future<bool> isDeviceSupported();
  Future<bool> authenticate(String reason);
}

class LocalAuthWindowsHelloGateway implements WindowsHelloGateway {
  LocalAuthWindowsHelloGateway([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isDeviceSupported() => _auth.isDeviceSupported();

  @override
  Future<bool> authenticate(String reason) => _auth.authenticate(
    localizedReason: reason,
    biometricOnly: false,
    persistAcrossBackgrounding: true,
  );
}

/// Windows Hello gate with actionable failure guidance. No silent bypass.
class WindowsBiometricAuthenticator
    implements BiometricAuthenticator, BiometricFailureMessage {
  WindowsBiometricAuthenticator({WindowsHelloGateway? gateway})
    : _gateway = gateway ?? LocalAuthWindowsHelloGateway();

  final WindowsHelloGateway _gateway;
  String? _lastFailureMessage;

  static const String setupHint =
      '请先在 Windows 设置 > 账户 > 登录选项 中设置 PIN 或生物识别，然后重试。';

  static const String unsupportedMessage =
      '未检测到可用的 Windows Hello。$setupHint 已拒绝读取凭证。';

  @override
  String? get lastFailureMessage => _lastFailureMessage;

  @override
  Future<bool> isAvailable() async {
    try {
      final supported = await _gateway.isDeviceSupported();
      if (!supported) {
        _lastFailureMessage = unsupportedMessage;
      }
      return supported;
    } catch (error) {
      _lastFailureMessage =
          '无法检查 Windows Hello 状态（$error）。$setupHint 已拒绝读取凭证。';
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    _lastFailureMessage = null;
    try {
      if (!await _gateway.isDeviceSupported()) {
        _lastFailureMessage = unsupportedMessage;
        return false;
      }
      final passed = await _gateway.authenticate(reason);
      if (!passed) {
        _lastFailureMessage =
            'Windows Hello 验证未通过或已取消。$setupHint 已拒绝读取凭证。';
      }
      return passed;
    } on LocalAuthException catch (error) {
      if (error.code == LocalAuthExceptionCode.userCanceled) {
        _lastFailureMessage =
            'Windows Hello 验证已取消。$setupHint 已拒绝读取凭证。';
      } else if (error.code == LocalAuthExceptionCode.noBiometricHardware ||
          error.code == LocalAuthExceptionCode.noBiometricsEnrolled ||
          error.code == LocalAuthExceptionCode.noCredentialsSet) {
        _lastFailureMessage = unsupportedMessage;
      } else {
        _lastFailureMessage =
            'Windows Hello 验证失败（${error.code.name}）。$setupHint 已拒绝读取凭证。';
      }
      return false;
    } catch (error) {
      _lastFailureMessage =
          'Windows Hello 验证不可用（$error）。$setupHint 已拒绝读取凭证。';
      return false;
    }
  }
}
