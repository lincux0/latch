import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/widgets/app_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('bottom sheet keeps square bottom corners above the keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(430, 932),
          viewInsets: EdgeInsets.only(bottom: 300),
        ),
        child: MaterialApp(
          theme: LatchTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    AppBottomSheet.show<void>(
                      context: context,
                      title: '编辑主机',
                      child: const SizedBox(height: 120),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    final panel = tester.widget<Container>(
      find.byKey(const ValueKey<String>('app-bottom-sheet-panel')),
    );
    final decoration = panel.decoration! as BoxDecoration;
    final radius = decoration.borderRadius! as BorderRadius;
    expect(radius.topLeft.x, AppRadii.sheet);
    expect(radius.topRight.x, AppRadii.sheet);
    expect(radius.bottomLeft, Radius.zero);
    expect(radius.bottomRight, Radius.zero);
  });
}
