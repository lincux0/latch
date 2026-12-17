import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/widgets/empty_state.dart';
import 'package:latch/widgets/liquid_glass.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('LiquidGlass is translucent and blurs content behind it', (
    tester,
  ) async {
    for (final theme in <ThemeData>[LatchTheme.light(), LatchTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Center(
              child: LiquidGlass(child: SizedBox(width: 120, height: 60)),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      final decoratedBoxes = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(LiquidGlass),
          matching: find.byType(DecoratedBox),
        ),
      );
      final gradient = decoratedBoxes
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.gradient)
          .whereType<LinearGradient>()
          .single;
      expect(gradient.colors, hasLength(2));
      for (final color in gradient.colors) {
        expect(color.a, lessThan(0.5));
        expect(color.a, greaterThanOrEqualTo(0.15));
      }
    }
  });

  testWidgets('EmptyState renders a single circular icon background', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: LatchTheme.light(),
        home: const Scaffold(
          body: EmptyState(icon: Icons.terminal_rounded, title: '空状态'),
        ),
      ),
    );
    final iconCircle = find.byKey(const ValueKey<String>('empty-state-icon'));
    expect(iconCircle, findsOneWidget);
    expect(tester.getSize(iconCircle), const Size(70, 70));
    final circularBackgrounds = find.descendant(
      of: find.byType(EmptyState),
      matching: find.byWidgetPredicate((widget) {
        if (widget is! Container) {
          return false;
        }
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.shape == BoxShape.circle;
      }),
    );
    expect(circularBackgrounds, findsOneWidget);
  });
}
