import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainee_app/features/splash/presentation/splash_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SplashOverlay', () {
    testWidgets('duration == Duration.zero renders child immediately without splash',
        (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: SplashOverlay(
            duration: Duration.zero,
            child: Scaffold(
              body: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Target Button'),
              ),
            ),
          ),
        ),
      );

      // Child is rendered
      expect(find.text('Target Button'), findsOneWidget);

      // Splash branding is not rendered
      expect(find.text('مركز تاج للتعويضات السنية'), findsNothing);

      // Tap works immediately
      await tester.tap(find.text('Target Button'));
      expect(tapped, isTrue);
    });

    testWidgets('duration > Duration.zero shows splash, blocks touches, then dismisses',
        (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: SplashOverlay(
            duration: const Duration(milliseconds: 1000),
            child: Scaffold(
              body: ElevatedButton(
                onPressed: () => tapped = true,
                child: const Text('Target Button'),
              ),
            ),
          ),
        ),
      );

      // Initial pump renders splash and child
      await tester.pump();
      expect(find.text('Target Button'), findsOneWidget);
      expect(find.text('مركز تاج للتعويضات السنية'), findsOneWidget);
      expect(find.text('TAJ DENTICS CENTER — ACADEMY'), findsOneWidget);

      // Tap is absorbed by splash overlay
      await tester.tap(find.text('Target Button'), warnIfMissed: false);
      expect(tapped, isFalse);

      // Advance time beyond duration + exit fade (1000ms + 250ms)
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Splash is dismissed
      expect(find.text('مركز تاج للتعويضات السنية'), findsNothing);

      // Tap now reaches the child button
      await tester.tap(find.text('Target Button'));
      expect(tapped, isTrue);
    });

    testWidgets('unmounting before timer completes disposes cleanly without error',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashOverlay(
            duration: Duration(milliseconds: 2000),
            child: SizedBox(key: ValueKey('splash_child')),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));

      // Replace with another widget to trigger dispose()
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(key: ValueKey('new_widget')),
        ),
      );

      // Pump remaining time to ensure no dangling timer fires on unmounted state
      await tester.pump(const Duration(milliseconds: 2500));
      expect(find.byKey(const ValueKey('new_widget')), findsOneWidget);
      expect(find.byKey(const ValueKey('splash_child')), findsNothing);
    });

    testWidgets('renders RTL directionality without assertion errors', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SplashOverlay(
            duration: Duration(milliseconds: 1000),
            child: SizedBox(),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(SplashOverlay), findsOneWidget);
      expect(find.byType(Directionality), findsWidgets);
    });
  });
}
