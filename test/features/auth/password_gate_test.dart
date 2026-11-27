import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:trainee_app/features/auth/domain/password_gate.dart';

void main() {
  group('PasswordGate (Phase #40 guard hardening)', () {
    test('starts unknown', () {
      final gate = PasswordGate(fetch: () async => false);
      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.isFetching, isFalse);
    });

    test('check with must_change=true resolves to mustChange', () async {
      final gate = PasswordGate(fetch: () async => true);
      await gate.check();
      expect(gate.status, PasswordGateStatus.mustChange);
      expect(gate.isFetching, isFalse);
    });

    test('check with must_change=false resolves to clear', () async {
      final gate = PasswordGate(fetch: () async => false);
      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);
    });

    test('check failure is fail-closed (error, not clear)', () async {
      final gate = PasswordGate(fetch: () async => throw Exception('offline'));
      await gate.check();
      expect(gate.status, PasswordGateStatus.error);
      expect(gate.isFetching, isFalse);
    });

    test('error state can be retried successfully', () async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return false;
      });

      await gate.check();
      expect(gate.status, PasswordGateStatus.error);

      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);
      expect(calls, 2);
    });

    test('concurrent checks share a single fetch', () async {
      final completer = Completer<bool>();
      var calls = 0;
      final gate = PasswordGate(fetch: () {
        calls++;
        return completer.future;
      });

      final first = gate.check();
      final second = gate.check();

      expect(gate.status, PasswordGateStatus.checking);
      expect(gate.isFetching, isTrue);
      expect(calls, 1);

      completer.complete(true);
      await Future.wait([first, second]);

      expect(gate.status, PasswordGateStatus.mustChange);
      expect(calls, 1);
    });

    test('recheck applies a server-side status change', () async {
      var mustChange = false;
      final gate = PasswordGate(fetch: () async => mustChange);

      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);

      mustChange = true;
      await gate.recheck();
      expect(gate.status, PasswordGateStatus.mustChange);

      mustChange = false;
      await gate.recheck();
      expect(gate.status, PasswordGateStatus.clear);
    });

    test('recheck failure keeps the last known state', () async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        if (calls == 2) throw Exception('offline');
        return false;
      });

      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);

      await gate.recheck();
      expect(calls, 2);
      expect(gate.status, PasswordGateStatus.clear);
    });

    test('recheck skips while state is unknown', () async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        return false;
      });

      await gate.recheck();
      expect(calls, 0);
      expect(gate.status, PasswordGateStatus.unknown);
    });

    test('check times out when fetch hangs, sets error, and releases inFlight on same instance', () async {
      final hangingCompleter = Completer<bool>();
      var attempt = 0;
      final gate = PasswordGate(
        fetch: () async {
          attempt++;
          if (attempt == 1) {
            return hangingCompleter.future;
          }
          return false; // second attempt succeeds
        },
        timeout: const Duration(milliseconds: 50),
      );

      final firstCheck = gate.check();
      expect(gate.status, PasswordGateStatus.checking);
      expect(gate.isFetching, isTrue);

      await firstCheck;
      expect(gate.status, PasswordGateStatus.error);
      expect(gate.isFetching, isFalse);

      // Verify that after timeout, a new check call on the EXACT SAME instance executes and succeeds
      final secondCheck = gate.check();
      expect(gate.status, PasswordGateStatus.checking);
      expect(gate.isFetching, isTrue);

      await secondCheck;
      expect(gate.status, PasswordGateStatus.clear);
      expect(gate.isFetching, isFalse);
      expect(attempt, 2);
    });

    test('recheck automatically recovers from error state when network returns', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return false; // connection restored
        },
      );

      await gate.check();
      expect(gate.status, PasswordGateStatus.error);
      expect(calls, 1);

      await gate.recheck();
      expect(calls, 2);
      expect(gate.status, PasswordGateStatus.clear);
    });

    test('recheck stays in error if network is still down', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          throw Exception('still offline');
        },
      );

      await gate.check();
      expect(gate.status, PasswordGateStatus.error);
      expect(calls, 1);

      await gate.recheck();
      expect(calls, 2);
      expect(gate.status, PasswordGateStatus.error);
    });

    test('markCleared flips status to clear', () async {
      final gate = PasswordGate(fetch: () async => true);
      await gate.check();
      expect(gate.status, PasswordGateStatus.mustChange);

      gate.markCleared();
      expect(gate.status, PasswordGateStatus.clear);
    });

    test('reset returns to unknown so the next session is re-checked', () async {
      final gate = PasswordGate(fetch: () async => false);
      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);

      gate.reset();
      expect(gate.status, PasswordGateStatus.unknown);
    });

    test('listeners are notified on status transitions', () async {
      final gate = PasswordGate(fetch: () async => false);
      var notifications = 0;
      gate.addListener(() => notifications++);

      await gate.check();

      // checking + clear
      expect(notifications, 2);
    });

    test('ensureFresh when unknown invokes check() and updates lastCheckedAt', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          return false;
        },
      );

      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.lastCheckedAt, isNull);

      await gate.ensureFresh(timeout: const Duration(seconds: 1));
      expect(calls, 1);
      expect(gate.status, PasswordGateStatus.clear);
      expect(gate.lastCheckedAt, isNotNull);
    });

    test('ensureFresh awaits active in-flight check future instead of returning early', () async {
      final completer = Completer<bool>();
      final gate = PasswordGate(fetch: () => completer.future);

      final checkFuture = gate.check();
      expect(gate.isFetching, isTrue);
      expect(gate.status, PasswordGateStatus.checking);

      var ensureFreshFinished = false;
      final freshFuture = gate.ensureFresh(timeout: const Duration(seconds: 2)).then((_) {
        ensureFreshFinished = true;
      });

      // While completer is unresolved, ensureFresh must NOT have finished yet
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ensureFreshFinished, isFalse);

      // Complete with mustChange = true
      completer.complete(true);
      await checkFuture;
      await freshFuture;

      expect(ensureFreshFinished, isTrue);
      expect(gate.status, PasswordGateStatus.mustChange);
      expect(gate.lastCheckedAt, isNotNull);
    });

    test('ensureFresh respects injectable short timeout and does not hang if fetch hangs', () async {
      final completer = Completer<bool>();
      final gate = PasswordGate(fetch: () => completer.future);

      final checkFuture = gate.check();
      // Wait with 30ms timeout
      final stopwatch = Stopwatch()..start();
      await gate.ensureFresh(timeout: const Duration(milliseconds: 30));
      stopwatch.stop();

      // Ensure it returned quickly within ~100ms and did not hang
      expect(stopwatch.elapsedMilliseconds, lessThan(300));
      // Background check is still in flight
      expect(gate.isFetching, isTrue);

      completer.complete(false);
      await checkFuture;
    });

    test('ensureFresh skips network call if status is clear and fresh within maxAge', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          return false;
        },
      );

      await gate.check();
      expect(calls, 1);
      final firstCheckTime = gate.lastCheckedAt;

      await gate.ensureFresh(maxAge: const Duration(minutes: 5));
      expect(calls, 1); // No new call
      expect(gate.lastCheckedAt, firstCheckTime);
    });

    test('ensureFresh skips network call if status is mustChange and fresh within maxAge', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          return true;
        },
      );

      await gate.check();
      expect(calls, 1);
      expect(gate.status, PasswordGateStatus.mustChange);

      await gate.ensureFresh(maxAge: const Duration(minutes: 5));
      expect(calls, 1); // No new call
    });

    test('ensureFresh triggers recheck if maxAge has elapsed', () async {
      var calls = 0;
      final gate = PasswordGate(
        fetch: () async {
          calls++;
          return false;
        },
      );

      await gate.check();
      expect(calls, 1);

      await gate.ensureFresh(maxAge: Duration.zero);
      expect(calls, 2);
    });

    test('reset clears lastCheckedAt and status to unknown', () async {
      final gate = PasswordGate(fetch: () async => false);
      await gate.check();
      expect(gate.status, PasswordGateStatus.clear);
      expect(gate.lastCheckedAt, isNotNull);

      gate.reset();
      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.lastCheckedAt, isNull);
    });
  });
}
