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

    test('Generation Token (Test A): hanging check completion after reset() does not alter status or lastCheckedAt', () async {
      final completer = Completer<bool>();
      final gate = PasswordGate(fetch: () => completer.future);

      final checkFuture = gate.check();
      expect(gate.status, PasswordGateStatus.checking);
      expect(gate.generation, 0);

      gate.reset();
      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.generation, 1);
      expect(gate.lastCheckedAt, isNull);

      // Old check resolves as mustChange = true
      completer.complete(true);
      await checkFuture;

      // Status must remain unknown and lastCheckedAt must remain null
      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.lastCheckedAt, isNull);
    });

    test('Generation Token (Test B): completion of stale check does not wipe activeCheckFuture or isFetching of new check', () async {
      final completer1 = Completer<bool>();
      final completer2 = Completer<bool>();
      var callCount = 0;

      final gate = PasswordGate(
        fetch: () {
          callCount++;
          return callCount == 1 ? completer1.future : completer2.future;
        },
      );

      final check1 = gate.check();
      expect(gate.generation, 0);
      expect(gate.isFetching, isTrue);

      gate.reset();
      expect(gate.generation, 1);

      // Start check for new user session
      final check2 = gate.check();
      expect(gate.isFetching, isTrue);
      final activeFutureBeforeOldCompletes = gate.activeCheckFuture;
      expect(activeFutureBeforeOldCompletes, isNotNull);

      // Stale check 1 completes in background
      completer1.complete(true);
      await check1;

      // Stale check must NOT have cleared activeCheckFuture or set isFetching to false
      expect(gate.isFetching, isTrue);
      expect(identical(gate.activeCheckFuture, activeFutureBeforeOldCompletes), isTrue);

      // Now check 2 completes as clear
      completer2.complete(false);
      await check2;

      expect(gate.isFetching, isFalse);
      expect(gate.status, PasswordGateStatus.clear);
      expect(gate.lastCheckedAt, isNotNull);
    });

    test('Generation Token (Test C): dead error path does not write error or overwrite unknown state', () async {
      final completer = Completer<bool>();
      final gate = PasswordGate(fetch: () => completer.future);

      final check = gate.check();
      expect(gate.status, PasswordGateStatus.checking);

      gate.reset();
      expect(gate.status, PasswordGateStatus.unknown);

      // Stale check fails with error
      completer.completeError(Exception('network crash during logout'));
      await check;

      // Dead error must NOT overwrite unknown with error
      expect(gate.status, PasswordGateStatus.unknown);
      expect(gate.lastCheckedAt, isNull);
    });

    test('Generation Token (Test D): check after reset launches a brand new fetch for the new user session', () async {
      var fetchCalls = 0;
      final completer1 = Completer<bool>();
      final completer2 = Completer<bool>();

      final gate = PasswordGate(
        fetch: () {
          fetchCalls++;
          return fetchCalls == 1 ? completer1.future : completer2.future;
        },
      );

      final check1 = gate.check();
      expect(fetchCalls, 1);

      gate.reset();

      // Second check must call fetch a second time rather than reusing check1
      final check2 = gate.check();
      expect(fetchCalls, 2);

      completer1.complete(true);
      completer2.complete(false);

      await check1;
      await check2;

      expect(gate.status, PasswordGateStatus.clear);
    });

    test('Generation Token (Test E): synchronous throwing fetch sets error and leaves isFetching false', () async {
      final gate = PasswordGate(
        fetch: () {
          // Throws synchronously without returning a future
          throw Exception('synchronous failure');
        },
      );

      await gate.check();
      expect(gate.status, PasswordGateStatus.error);
      expect(gate.isFetching, isFalse);
      expect(gate.activeCheckFuture, isNull);
    });
  });
}
