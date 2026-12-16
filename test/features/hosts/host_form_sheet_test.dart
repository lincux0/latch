import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/hosts/presentation/host_form_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('required field errors clear as soon as values become valid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: LatchTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(child: HostFormSheet()),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('save-host-button')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('save-host-button')));
    await tester.pump();

    expect(find.text('请输入主机名称'), findsOneWidget);
    expect(find.text('请输入主机地址'), findsOneWidget);
    expect(find.text('请输入密码'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('host-name-field')),
      '东京测试',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-address-field')),
      '203.0.113.10',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-secret-field')),
      'super-secret',
    );
    await tester.pump();

    expect(find.text('请输入主机名称'), findsNothing);
    expect(find.text('请输入主机地址'), findsNothing);
    expect(find.text('请输入密码'), findsNothing);
  });
}
