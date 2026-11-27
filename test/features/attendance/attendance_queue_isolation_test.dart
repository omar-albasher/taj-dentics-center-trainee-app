import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trainee_app/features/attendance/data/attendance_queue_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AttendanceQueueService.instance.mockUserId = null;
  });

  group('AttendanceQueueService Isolation Tests (Package 1 Hardening)', () {
    test('enqueue returns false and stores nothing if user session is absent', () async {
      final service = AttendanceQueueService.instance;
      service.mockUserId = null;

      final result = await service.enqueue(
        qrToken: 'token-no-auth',
        scannedAt: DateTime.now(),
      );

      expect(result, isFalse);
      expect(await service.getPendingCount(), 0);
    });

    test('stores items strictly scoped to the authenticated user ID', () async {
      final service = AttendanceQueueService.instance;

      // User A enqueues
      service.mockUserId = 'user-A';
      final okA1 = await service.enqueue(
        qrToken: 'token-A1',
        scannedAt: DateTime.now(),
      );
      final okA2 = await service.enqueue(
        qrToken: 'token-A2',
        scannedAt: DateTime.now(),
      );
      expect(okA1, isTrue);
      expect(okA2, isTrue);

      final queueA = await service.getQueue('user-A');
      expect(queueA.length, 2);
      expect(queueA.every((item) => item.userId == 'user-A'), isTrue);

      // User B inspects queue -> must be completely empty!
      service.mockUserId = 'user-B';
      final queueBInitial = await service.getQueue('user-B');
      expect(queueBInitial, isEmpty);
      expect(await service.getPendingCount('user-B'), 0);

      // User B enqueues their own item
      final okB = await service.enqueue(
        qrToken: 'token-B1',
        scannedAt: DateTime.now(),
      );
      expect(okB, isTrue);

      final queueB = await service.getQueue('user-B');
      expect(queueB.length, 1);
      expect(queueB.first.userId, 'user-B');

      // User A's queue remains untouched with 2 items
      final queueAFinal = await service.getQueue('user-A');
      expect(queueAFinal.length, 2);
    });

    test('legacy queue items without user_id are strictly dropped during deserialization', () async {
      final prefs = await SharedPreferences.getInstance();
      final userKey = AttendanceQueueService.userQueueKey('user-A');

      // Inject legacy items into SharedPreferences: one with user_id, one without
      final legacyData = [
        {
          'id': 'legacy-item-1',
          'qr_token': 'token-legacy-missing-user',
          'scanned_at': DateTime.now().toIso8601String(),
          'retry_count': 0,
        },
        {
          'id': 'legacy-item-2',
          'user_id': '', // empty user_id
          'qr_token': 'token-legacy-empty-user',
          'scanned_at': DateTime.now().toIso8601String(),
          'retry_count': 0,
        },
        {
          'id': 'valid-item-3',
          'user_id': 'user-A',
          'qr_token': 'token-valid-user-A',
          'scanned_at': DateTime.now().toIso8601String(),
          'retry_count': 0,
        },
      ];

      await prefs.setString(userKey, jsonEncode(legacyData));

      final service = AttendanceQueueService.instance;
      service.mockUserId = 'user-A';

      final queue = await service.getQueue('user-A');

      // Only valid-item-3 must be parsed; the unowned/empty items must be dropped
      expect(queue.length, 1);
      expect(queue.first.id, 'valid-item-3');
      expect(queue.first.userId, 'user-A');
    });

    test('clearUserQueue only clears the designated user queue without touching others', () async {
      final service = AttendanceQueueService.instance;

      await service.enqueue(
        qrToken: 'token-A',
        scannedAt: DateTime.now(),
        userId: 'user-A',
      );
      await service.enqueue(
        qrToken: 'token-B',
        scannedAt: DateTime.now(),
        userId: 'user-B',
      );

      expect(await service.getPendingCount('user-A'), 1);
      expect(await service.getPendingCount('user-B'), 1);

      // Clear User A's queue
      await service.clearUserQueue('user-A');

      expect(await service.getPendingCount('user-A'), 0);
      expect(await service.getPendingCount('user-B'), 1);
    });

    test('duplicate scan while offline returns true and does not duplicate in queue', () async {
      final service = AttendanceQueueService.instance;
      service.mockUserId = 'user-A';
      final now = DateTime.now();

      final first = await service.enqueue(qrToken: 'dup-token', scannedAt: now);
      expect(first, isTrue);
      expect(await service.getPendingCount('user-A'), 1);

      // Second attempt with exact same token returns true (idempotent success)
      final second = await service.enqueue(qrToken: 'dup-token', scannedAt: now);
      expect(second, isTrue);
      expect(await service.getPendingCount('user-A'), 1);
    });

    test('purgeLegacyQueueIfPresent removes unowned legacy offline queue from SharedPreferences', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AttendanceQueueService.legacyQueueKey, 'some-old-raw-json');
      expect(prefs.containsKey(AttendanceQueueService.legacyQueueKey), isTrue);

      final service = AttendanceQueueService.instance;
      await service.purgeLegacyQueueIfPresent();
      expect(prefs.containsKey(AttendanceQueueService.legacyQueueKey), isFalse);
    });

    test('processQueue aborts immediately if user switches during loop', () async {
      final service = AttendanceQueueService.instance;
      service.mockUserId = 'user-A';

      await service.enqueue(qrToken: 'token-1', scannedAt: DateTime.now());
      await service.enqueue(qrToken: 'token-2', scannedAt: DateTime.now());

      // If live user becomes user-B:
      service.mockUserId = 'user-B';
      // Attempting to process user-A's items while live user is user-B must immediately abort
      final synced = await service.processQueue('user-A');
      expect(synced, 0);

      // user-A queue remains safely preserved
      final queueA = await service.getQueue('user-A');
      expect(queueA.length, 2);
    });
  });
}
