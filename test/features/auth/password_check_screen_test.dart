import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trainee_app/features/auth/domain/password_gate.dart';
import 'package:trainee_app/features/auth/presentation/password_check_screen.dart';

Widget _harness(PasswordGate gate, {String initialLocation = '/password-check'}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    refreshListenable: gate,
    routes: [
      GoRoute(
        path: '/password-check',
        builder: (_, __) => PasswordCheckScreen(gate: gate),
      ),
      GoRoute(
        path: '/home',
        builder: (_, __) => const Scaffold(body: Text('HOME')),
      ),
      GoRoute(
        path: '/change-password',
        builder: (_, __) => const Scaffold(body: Text('CHANGE')),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router);
}

void main() {
  group('PasswordCheckScreen (Phase #40 fail-closed gate)', () {
    testWidgets('shows progress while the state is being fetched',
        (tester) async {
      final completer = Completer<bool>();
      final gate = PasswordGate(fetch: () => completer.future);

      await tester.pumpWidget(_harness(gate));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('جارٍ التحقق من حالة كلمة المرور...'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
      expect(gate.status, PasswordGateStatus.checking);

      completer.complete(false);
      await tester.pumpAndSettle();

      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('navigates to change-password when must_change is true',
        (tester) async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        return true;
      });

      await tester.pumpWidget(_harness(gate));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(find.text('CHANGE'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
    });

    testWidgets('shows retry UI on failure and recovers on retry',
        (tester) async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return false;
      });

      await tester.pumpWidget(_harness(gate));
      await tester.pumpAndSettle();

      expect(gate.status, PasswordGateStatus.error);
      expect(find.text('تعذر التحقق من حالة كلمة المرور'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);

      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(gate.status, PasswordGateStatus.clear);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('does not re-fetch when the gate already knows the state',
        (tester) async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        return false;
      });
      await gate.check();
      expect(calls, 1);

      await tester.pumpWidget(_harness(gate));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(find.text('HOME'), findsOneWidget);
    });
  });
}
