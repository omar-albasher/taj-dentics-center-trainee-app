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

    test('recheck skips while state is error (explicit retry only)', () async {
      var calls = 0;
      final gate = PasswordGate(fetch: () async {
        calls++;
        throw Exception('offline');
      });

      await gate.check();
      expect(gate.status, PasswordGateStatus.error);

      await gate.recheck();
      expect(calls, 1);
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
  });
}
