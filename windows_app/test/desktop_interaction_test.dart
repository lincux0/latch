import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch_windows/platform/windows_biometric_authenticator.dart';
import 'package:latch_windows/platform/windows_platform_policy.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/console_fakes.dart';

const HostProfile _host = HostProfile(
  id: 'h1',
  name: '东京生产',
  host: '203.0.113.10',
  port: 22,
  username: 'deploy',
  osTag: 'Ubuntu 24.04',
  knownFingerprint: 'SHA256:test',
);

const AgentSessionView _session = AgentSessionView(
  id: 'ses_w3',
  title: 'Windows 回归会话',
  directory: '/srv/app',
  updatedAtMs: 1765796160000,
  source: 'opencode',
);

class _UnsupportedHelloGateway implements WindowsHelloGateway {
  @override
  Future<bool> isDeviceSupported() async => false;

  @override
  Future<bool> authenticate(String reason) async {
    throw StateError('authenticate should not run on unsupported device');
  }
}

Future<void> _pumpWorkspace(
  WidgetTester tester,
  FakeHostConsoleGateway gateway, {
  WindowsBiometricAuthenticator? biometrics,
  Map<String, String>? storedSettings,
  Size logicalSize = const Size(430, 932),
  double dpr = 1.0,
}) async {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(logicalSize.width * dpr, logicalSize.height * dpr);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
        hostConsoleGatewayProvider.overrideWithValue(gateway),
        secureKeyValueStoreProvider.overrideWithValue(
          InMemorySecureKeyValueStore(storedSettings),
        ),
        if (biometrics != null)
          biometricAuthenticatorProvider.overrideWithValue(biometrics),
      ],
      child: MaterialApp(
        theme: LatchTheme.dark(),
        home: const HostWorkspacePage(host: _host),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _openCommandTab(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('workspace-tab-command')),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int attempts = 30,
}) async {
  for (var i = 0; i < attempts; i++) {
    if (condition()) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  Map<String, String>? storedSettings,
  double dpr = 1.0,
  Size logicalSize = const Size(430, 932),
}) async {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(logicalSize.width * dpr, logicalSize.height * dpr);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
        secureKeyValueStoreProvider.overrideWithValue(
          InMemorySecureKeyValueStore(storedSettings),
        ),
      ],
      child: MaterialApp(
        theme: LatchTheme.dark(),
        home: const SettingsPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

String? _focusedFieldKey(WidgetTester tester) {
  for (final key in <String>[
    'host-name-field',
    'host-address-field',
    'host-port-field',
    'host-username-field',
    'host-os-tag-field',
    'host-secret-field',
  ]) {
    final editable = find.descendant(
      of: find.byKey(ValueKey<String>(key)),
      matching: find.byType(EditableText),
    );
    if (editable.evaluate().isNotEmpty &&
        tester.widget<EditableText>(editable.first).focusNode.hasFocus) {
      return key;
    }
  }
  return null;
}

void main() {
  late FakeHostConsoleGateway gateway;

  setUp(() {
    gateway = FakeHostConsoleGateway();
  });

  tearDown(() {
    gateway.dispose();
  });

  testWidgets('command input sends IME-committed text with Windows policy', (
    tester,
  ) async {
    await _pumpWorkspace(tester, gateway);
    await _openCommandTab(tester);
    final fieldFinder = find.byKey(
      const ValueKey<String>('command-input-field'),
    );
    final field = tester.widget<TextField>(fieldFinder);
    expect(field.textInputAction, TextInputAction.send);
    expect(field.onSubmitted, isNotNull);

    await tester.tap(fieldFinder);
    await tester.pump();
    await tester.showKeyboard(fieldFinder);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'echo 你好',
        composing: TextRange(start: 5, end: 7),
      ),
    );
    await tester.pump();
    expect(tester.widget<TextField>(fieldFinder).controller!.text, 'echo 你好');
    expect(gateway.executed, isEmpty);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'echo 你好',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(gateway.executed.single.command, 'echo 你好');
  });

  testWidgets('multiline command setting ignores newline action and sends by button', (
    tester,
  ) async {
    gateway.riskEvaluator = (command) => const CommandRiskView(
      level: CommandRiskLevel.safe,
      reason: '回归测试仅验证输入行为',
    );
    await _pumpWorkspace(
      tester,
      gateway,
      storedSettings: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'sendCommandOnEnter': false,
        }),
      },
    );
    await _openCommandTab(tester);
    final fieldFinder = find.byKey(
      const ValueKey<String>('command-input-field'),
    );
    final field = tester.widget<TextField>(fieldFinder);
    expect(field.keyboardType, TextInputType.multiline);
    expect(field.textInputAction, TextInputAction.newline);
    expect(field.maxLines, 3);

    await tester.enterText(fieldFinder, 'echo one\necho two');
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump(const Duration(milliseconds: 100));
    expect(gateway.executed, isEmpty);

    await tester.tap(
      find.byKey(const ValueKey<String>('run-command-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(gateway.executed.single.command, 'echo one\necho two');
  });

  testWidgets('high-risk Windows Hello prompt shows Windows wording and Esc closes sheet', (
    tester,
  ) async {
    final biometrics = WindowsBiometricAuthenticator(
      gateway: _UnsupportedHelloGateway(),
    );
    await _pumpWorkspace(tester, gateway, biometrics: biometrics);
    await _openCommandTab(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'rm -rf /tmp/w3',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('run-command-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.text('使用 Windows Hello 放行'),
      findsOneWidget,
    );
    expect(find.textContaining('生物识别'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey<String>('high-risk-biometric-button')),
    );
    await tester.pump();
    expect(find.textContaining('Windows 设置'), findsOneWidget);
    expect(gateway.executed, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('high-risk-biometric-button')),
      findsNothing,
    );
  });

  testWidgets('agent input stays multiline and sends by button at minimum window', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[_session];
    await _pumpWorkspace(
      tester,
      gateway,
      logicalSize: const Size(390, 720),
      dpr: 2.0,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-agent')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await _pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);

    final fieldFinder = find.byKey(
      const ValueKey<String>('agent-input-field'),
    );
    final field = tester.widget<TextField>(fieldFinder);
    expect(field.textInputAction, TextInputAction.newline);
    expect(field.maxLines, 5);
    await tester.enterText(fieldFinder, '第一行\n第二行');
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump(const Duration(milliseconds: 100));
    expect(gateway.sentInputs, isEmpty);

    await tester.tap(
      find.byKey(const ValueKey<String>('agent-send-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(utf8.decode(gateway.sentInputs.last.data), contains('第二行'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows approval bar stays actionable at minimum window and 200% DPR', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[_session];
    await _pumpWorkspace(
      tester,
      gateway,
      logicalSize: const Size(390, 720),
      dpr: 2.0,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-agent')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await _pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.promptDetected,
        promptType: 'yes_no',
        summary: 'Allow this tool to run command? [y/N]',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    final approval = find.byKey(
      const ValueKey<String>('agent-approval-bar'),
    );
    expect(approval, findsOneWidget);
    final approve = find.byKey(
      const ValueKey<String>('agent-approve-button'),
    );
    expect(approve, findsOneWidget);
    expect(tester.getRect(approve).right, lessThanOrEqualTo(390));
    expect(tester.getRect(approve).bottom, lessThanOrEqualTo(720));
    await tester.tap(approve);
    await tester.pump();
    expect(utf8.decode(gateway.sentInputs.last.data), 'y\r');
  });

  testWidgets('Esc closes host form sheet and fields follow Tab order', (
    tester,
  ) async {
    await _pumpSettings(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-add-host-tile')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('Windows Hello'), findsOneWidget);
    expect(find.textContaining('生物识别'), findsNothing);

    final nameFinder = find.byKey(
      const ValueKey<String>('host-name-field'),
    );
    await tester.ensureVisible(nameFinder);
    await tester.pump();
    await tester.tap(nameFinder);
    await tester.pump();
    expect(_focusedFieldKey(tester), 'host-name-field');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_focusedFieldKey(tester), 'host-address-field');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_focusedFieldKey(tester), 'host-port-field');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('app-bottom-sheet-panel')), findsNothing);
  });

  testWidgets('mouse wheel scrolls settings at minimum window', (
    tester,
  ) async {
    await _pumpSettings(tester, logicalSize: const Size(390, 720));
    final scrollable = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    ).first;
    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(ListView).first)),
    );
    await tester.sendEventToBinding(
      pointer.scroll(const Offset(0, 360)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final after = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(after, greaterThan(before));
  });

  testWidgets('mouse hover shows tooltip on Windows controls', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(430, 932);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const AppearancePage(),
        ),
      ),
    );
    await tester.pump();
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(
      tester.getCenter(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('切换浅色 / 深色主题'), findsOneWidget);
  });
}
