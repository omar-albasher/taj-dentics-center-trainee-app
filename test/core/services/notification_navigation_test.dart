import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trainee_app/core/services/notification_service.dart';
import 'package:trainee_app/features/auth/domain/password_gate.dart';

GoRouter _buildTestRouter({
  required PasswordGate gate,
  required List<String> pushedRoutes,
}) {
  return GoRouter(
    initialLocation: '/home',
    refreshListenable: gate,
    redirect: (context, state) {
      return resolveAuthRedirect(
        location: state.uri.toString(),
        hasSession: true,
        role: 'trainee',
        hasSeenIntro: true,
        passwordStatus: gate.status,
      );
    },
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, __) => const Scaffold(body: Text('HOME')),
      ),
      GoRoute(
        path: '/payments',
        builder: (_, __) {
          pushedRoutes.add('/payments');
          return const Scaffold(body: Text('PAYMENTS'));
        },
      ),
      GoRoute(
        path: '/surveys',
        builder: (_, __) {
          pushedRoutes.add('/surveys');
          return const Scaffold(body: Text('SURVEYS'));
        },
      ),
      GoRoute(
        path: '/survey-form',
        builder: (_, state) {
          final loc = state.uri.toString();
          pushedRoutes.add(loc);
          return Scaffold(
            body: Text('SURVEY_FORM:${state.uri.queryParameters['dispatch_id'] ?? ''}'),
          );
        },
      ),
      GoRoute(
        path: '/password-check',
        builder: (_, state) {
          pushedRoutes.add(state.uri.toString());
          return const Scaffold(body: Text('PASSWORD_CHECK'));
        },
      ),
      GoRoute(
        path: '/change-password',
        builder: (_, __) {
          pushedRoutes.add('/change-password');
          return const Scaffold(body: Text('CHANGE_PASSWORD'));
        },
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Notification Navigation Hardening (Package 2)', () {
    testWidgets('rejects unallowed route without touching gate or router',
        (tester) async {
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () async => false);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      pushedRoutes.clear();

      await handleNotificationNavigation(
        route: '/unallowed-secret-screen',
        gate: gate,
        router: router,
      );
      await tester.pumpAndSettle();

      expect(pushedRoutes, isEmpty);
      expect(gate.status, PasswordGateStatus.unknown);
    });

    testWidgets(
        'notification tap awaits active in-flight check and navigates to route if clear',
        (tester) async {
      final completer = Completer<bool>();
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () => completer.future);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      // Trigger background check (as in resumed)
      final checkFuture = gate.check();
      expect(gate.isFetching, isTrue);

      var navFinished = false;
      final navFuture = handleNotificationNavigation(
        route: '/payments',
        gate: gate,
        router: router,
        timeout: const Duration(seconds: 1),
      ).then((_) => navFinished = true);

      await tester.pump(const Duration(milliseconds: 20));
      expect(navFinished, isFalse);
      expect(find.text('PAYMENTS'), findsNothing);

      // Complete fetch as clear (mustChange = false)
      completer.complete(false);
      await checkFuture;
      await navFuture;
      await tester.pumpAndSettle();

      expect(navFinished, isTrue);
      expect(gate.status, PasswordGateStatus.clear);
      expect(find.text('PAYMENTS'), findsOneWidget);
    });

    testWidgets(
        'notification tap awaits active in-flight check and redirects to change-password if mustChange',
        (tester) async {
      final completer = Completer<bool>();
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () => completer.future);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      // Start check
      final checkFuture = gate.check();

      final navFuture = handleNotificationNavigation(
        route: '/payments',
        gate: gate,
        router: router,
        timeout: const Duration(seconds: 1),
      );

      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('PAYMENTS'), findsNothing);

      // Complete fetch as mustChange = true
      completer.complete(true);
      await checkFuture;
      await navFuture;
      await tester.pumpAndSettle();

      expect(gate.status, PasswordGateStatus.mustChange);
      // Destination screen PAYMENTS was NEVER shown; redirected to change-password
      expect(find.text('PAYMENTS'), findsNothing);
      expect(find.text('CHANGE_PASSWORD'), findsOneWidget);
    });

    testWidgets(
        'notification tap bounds timeout and preserves next via redirect when check hangs',
        (tester) async {
      final completer = Completer<bool>();
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () => completer.future);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final checkFuture = gate.check();

      // Tap notification with short 50ms timeout
      final navFuture = handleNotificationNavigation(
        route: '/payments',
        gate: gate,
        router: router,
        timeout: const Duration(milliseconds: 50),
      );

      // Fast forward past the 50ms timeout
      await tester.pump(const Duration(milliseconds: 60));
      await navFuture;
      await tester.pumpAndSettle();

      // Because check was still checking, router safely routed to password-check preserving ?next=/payments
      expect(find.text('PAYMENTS'), findsNothing);
      expect(find.text('PASSWORD_CHECK'), findsOneWidget);
      expect(
          pushedRoutes.any((r) =>
              r.contains('/password-check') && r.contains('next=%2Fpayments')),
          isTrue);

      completer.complete(false);
      await checkFuture;
    });

    testWidgets(
        'notification tap on cold start with unknown status triggers check() and succeeds',
        (tester) async {
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () async => false);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(gate.status, PasswordGateStatus.unknown);

      await handleNotificationNavigation(
        route: '/surveys',
        gate: gate,
        router: router,
        timeout: const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();

      expect(gate.status, PasswordGateStatus.clear);
      expect(find.text('SURVEYS'), findsOneWidget);
    });

    test('resolveNotificationTarget maps valid survey dispatch_id to /survey-form', () {
      expect(
        resolveNotificationTarget(
          route: '/surveys',
          dispatchId: '123e4567-e89b-12d3-a456-426614174000',
          type: 'survey_reminder',
        ),
        '/survey-form?dispatch_id=123e4567-e89b-12d3-a456-426614174000',
      );

      expect(
        resolveNotificationTarget(
          route: '/surveys',
          dispatchId: '../bad/id',
          type: 'survey_reminder',
        ),
        '/surveys',
      );

      expect(
        resolveNotificationTarget(
          route: '/evil-route',
          dispatchId: '123',
          type: 'survey_reminder',
        ),
        isNull,
      );
    });

    testWidgets(
        'survey notification with dispatch_id deep-links straight to /survey-form when clear',
        (tester) async {
      final pushedRoutes = <String>[];
      final gate = PasswordGate(fetch: () async => false);
      final router = _buildTestRouter(gate: gate, pushedRoutes: pushedRoutes);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await handleNotificationNavigation(
        route: '/surveys',
        dispatchId: 'disp-abc-123',
        type: 'survey_reminder',
        gate: gate,
        router: router,
        timeout: const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();

      expect(find.text('SURVEY_FORM:disp-abc-123'), findsOneWidget);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });
  });
}
