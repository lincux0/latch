import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:local_auth/local_auth.dart';
import 'package:latch_windows/platform/windows_biometric_authenticator.dart';

class _FakeHelloGateway implements WindowsHelloGateway {
  _FakeHelloGateway({
    this.supported = true,
    this.authenticateResult = true,
  });

  bool supported;
  bool authenticateResult;
  Object? authenticateError;
  int authenticateCalls = 0;
  String? lastReason;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    authenticateCalls++;
    lastReason = reason;
    final error = authenticateError;
    if (error != null) {
      throw error;
    }
    return authenticateResult;
  }
}

void main() {
  const credential = HostCredential(
    authMethod: HostAuthMethod.password,
    secret: 'windows-secret',
  );

  test('unsupported Windows Hello exposes actionable setup message', () async {
    final gateway = _FakeHelloGateway(supported: false);
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);

    expect(await authenticator.isAvailable(), isFalse);
    expect(authenticator.lastFailureMessage, contains('Windows Hello'));
    expect(authenticator.lastFailureMessage, contains('Windows 设置'));

    expect(await authenticator.authenticate('验证身份'), isFalse);
    expect(gateway.authenticateCalls, 0);
    expect(authenticator.lastFailureMessage, contains('Windows 设置'));
  });

  test('supported Windows Hello passes and clears stale failure', () async {
    final gateway = _FakeHelloGateway(supported: true);
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);
    gateway.authenticateResult = false;
    expect(await authenticator.authenticate('失败'), isFalse);
    expect(authenticator.lastFailureMessage, isNotNull);

    gateway.authenticateResult = true;
    expect(await authenticator.authenticate('验证身份'), isTrue);
    expect(gateway.lastReason, '验证身份');
    expect(authenticator.lastFailureMessage, isNull);
  });

  test('cancelled or failed Windows Hello explains how to enable it', () async {
    final gateway = _FakeHelloGateway(supported: true, authenticateResult: false);
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);

    expect(await authenticator.authenticate('验证身份'), isFalse);
    expect(authenticator.lastFailureMessage, contains('取消'));
    expect(authenticator.lastFailureMessage, contains('Windows 设置'));
  });

  test('LocalAuthException codes map to setup guidance', () async {
    final gateway = _FakeHelloGateway(supported: true)
      ..authenticateError = const LocalAuthException(
        code: LocalAuthExceptionCode.noBiometricsEnrolled,
      );
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);

    expect(await authenticator.authenticate('验证身份'), isFalse);
    expect(authenticator.lastFailureMessage, contains('Windows Hello'));
    expect(authenticator.lastFailureMessage, contains('Windows 设置'));

    gateway.authenticateError = const LocalAuthException(
      code: LocalAuthExceptionCode.deviceError,
      description: 'driver failure',
    );
    expect(await authenticator.authenticate('验证身份'), isFalse);
    expect(authenticator.lastFailureMessage, contains('deviceError'));
  });

  test('credential vault rejects unsupported device without reading', () async {
    final store = InMemorySecureKeyValueStore();
    final authenticator = WindowsBiometricAuthenticator(
      gateway: _FakeHelloGateway(supported: false),
    );
    final vault = CredentialVault(store, authenticator);
    await vault.saveCredential('host-1', credential);

    await expectLater(
      vault.readCredential('host-1'),
      throwsA(
        isA<CredentialAccessDeniedException>().having(
          (error) => error.message,
          'message',
          allOf(contains('Windows Hello'), contains('Windows 设置')),
        ),
      ),
    );
    expect(
      await vault.hasCredential('host-1'),
      isTrue,
      reason: 'denied access must not delete the stored credential',
    );
  });

  test('credential vault reads only after Windows Hello passes', () async {
    final store = InMemorySecureKeyValueStore();
    final gateway = _FakeHelloGateway(supported: true);
    final vault = CredentialVault(
      store,
      WindowsBiometricAuthenticator(gateway: gateway),
    );
    await vault.saveCredential('host-1', credential);

    final restored = await vault.readCredential('host-1');
    expect(restored?.secret, 'windows-secret');
    expect(gateway.authenticateCalls, 1);
  });

  test('isAvailable clears stale failure message when device becomes ready', () async {
    final gateway = _FakeHelloGateway(supported: false);
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);

    expect(await authenticator.isAvailable(), isFalse);
    expect(authenticator.lastFailureMessage, isNotNull);

    gateway.supported = true;
    expect(await authenticator.isAvailable(), isTrue);
    expect(authenticator.lastFailureMessage, isNull);
  });

  test('concurrent authenticate calls serialize and use generic denial copy', () async {
    final firstCompleter = Completer<bool>();
    final order = <String>[];
    final gateway = _QueuedHelloGateway(
      onAuthenticate: (reason) {
        order.add('start:$reason');
        if (reason == 'first') {
          return firstCompleter.future.whenComplete(() => order.add('end:first'));
        }
        order.add('end:$reason');
        return Future<bool>.value(false);
      },
    );
    final authenticator = WindowsBiometricAuthenticator(gateway: gateway);

    final firstFuture = authenticator.authenticate('first');
    final secondFuture = authenticator.authenticate('second');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(order, <String>['start:first']);

    firstCompleter.complete(true);
    expect(await firstFuture, isTrue);
    expect(await secondFuture, isFalse);
    expect(order, <String>['start:first', 'end:first', 'start:second', 'end:second']);
    expect(authenticator.lastFailureMessage, contains('已拒绝执行当前操作'));
    expect(authenticator.lastFailureMessage, isNot(contains('已拒绝读取凭证')));
  });
}

class _QueuedHelloGateway implements WindowsHelloGateway {
  _QueuedHelloGateway({required this.onAuthenticate});

  final Future<bool> Function(String reason) onAuthenticate;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> authenticate(String reason) => onAuthenticate(reason);
}
