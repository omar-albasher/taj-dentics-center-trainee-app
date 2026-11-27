import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class QueuedAttendance {
  final String id;
  final String userId;
  final String qrToken;
  final DateTime scannedAt;
  final int retryCount;

  const QueuedAttendance({
    required this.id,
    this.userId = '',
    required this.qrToken,
    required this.scannedAt,
    this.retryCount = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'qr_token': qrToken,
        'scanned_at': scannedAt.toIso8601String(),
        'retry_count': retryCount,
      };

  factory QueuedAttendance.fromJson(Map<String, dynamic> json) =>
      QueuedAttendance(
        id: json['id'] as String,
        userId: json['user_id'] as String? ?? '',
        qrToken: json['qr_token'] as String,
        scannedAt: DateTime.parse(json['scanned_at'] as String),
        retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
      );

  static QueuedAttendance? tryFromJson(Map<String, dynamic> json) {
    final userId = json['user_id'] as String?;
    if (userId == null || userId.isEmpty) return null;
    try {
      return QueuedAttendance(
        id: json['id'] as String,
        userId: userId,
        qrToken: json['qr_token'] as String,
        scannedAt: DateTime.parse(json['scanned_at'] as String),
        retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  QueuedAttendance copyWith({int? retryCount, String? userId}) =>
      QueuedAttendance(
        id: id,
        userId: userId ?? this.userId,
        qrToken: qrToken,
        scannedAt: scannedAt,
        retryCount: retryCount ?? this.retryCount,
      );
}

class AttendanceQueueService {
  AttendanceQueueService._();
  static final AttendanceQueueService instance = AttendanceQueueService._();

  static const String legacyQueueKey = 'offline_attendance_queue';
  static String userQueueKey(String userId) => 'offline_attendance_queue:$userId';

  @visibleForTesting
  String? mockUserId;

  String? get _currentUserId {
    if (mockUserId != null) return mockUserId;
    try {
      return _client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  SupabaseClient get _client => Supabase.instance.client;
  bool _isProcessing = false;

  /// Retrieves queued attendance for the given or current user.
  /// Legacy items lacking a valid [user_id] are strictly dropped.
  Future<List<QueuedAttendance>> getQueue([String? userId]) async {
    final effectiveUserId = userId ?? _currentUserId;
    if (effectiveUserId == null || effectiveUserId.isEmpty) return [];

    try {
      await purgeLegacyQueueIfPresent();
      final prefs = await SharedPreferences.getInstance();
      final key = userQueueKey(effectiveUserId);
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return [];
      final List decoded = jsonDecode(raw);
      final result = <QueuedAttendance>[];
      for (final e in decoded) {
        if (e is Map) {
          final item = QueuedAttendance.tryFromJson(Map<String, dynamic>.from(e));
          if (item != null && item.userId == effectiveUserId) {
            result.add(item);
          }
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveQueue(String userId, List<QueuedAttendance> queue) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(queue.map((e) => e.toJson()).toList());
    await prefs.setString(userQueueKey(userId), encoded);
  }

  /// يُمنع الحفظ إذا غابت جلسة المستخدم
  Future<bool> enqueue({
    required String qrToken,
    required DateTime scannedAt,
    String? userId,
  }) async {
    final effectiveUserId = userId ?? _currentUserId;
    if (effectiveUserId == null || effectiveUserId.isEmpty) {
      return false;
    }

    final queue = await getQueue(effectiveUserId);
    // Prevent duplicate entries for the same token in user's queue
    final existingIndex = queue.indexWhere((e) => e.qrToken == qrToken);
    if (existingIndex >= 0) {
      return true; // محفوظ مسبقاً في الطابور -> نجاح idempotent
    }

    final newItem = QueuedAttendance(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: effectiveUserId,
      qrToken: qrToken,
      scannedAt: scannedAt,
    );
    queue.add(newItem);
    await _saveQueue(effectiveUserId, queue);
    return true;
  }

  Future<int> getPendingCount([String? userId]) async {
    final queue = await getQueue(userId);
    return queue.length;
  }

  /// مسح طابور المستخدم المحدد أو الحالي فقط
  Future<void> clearUserQueue([String? userId]) async {
    final effectiveUserId = userId ?? _currentUserId;
    if (effectiveUserId == null || effectiveUserId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(userQueueKey(effectiveUserId));
  }

  /// تطهير المفتاح القديم العام لمرة واحدة لمنع بقاء رموز QR مهملة على القرص
  Future<void> purgeLegacyQueueIfPresent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(legacyQueueKey)) {
        await prefs.remove(legacyQueueKey);
      }
    } catch (_) {}
  }

  Timer? _syncTimer;

  void startPeriodicSync({Duration interval = const Duration(minutes: 2)}) {
    _syncTimer?.cancel();
    processQueue();
    _syncTimer = Timer.periodic(interval, (_) => processQueue());
  }

  void stopPeriodicSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  /// Processes pending items in the offline queue for the currently authenticated user.
  /// Never sends an item with someone else's session.
  Future<int> processQueue([String? userId]) async {
    if (_isProcessing) return 0;
    _isProcessing = true;

    try {
      final currentUserId = userId ?? _currentUserId;
      if (currentUserId == null || currentUserId.isEmpty) return 0;

      final queue = await getQueue(currentUserId);
      if (queue.isEmpty) return 0;

      final now = DateTime.now();
      final resolvedIds = <String>{};
      int syncedCount = 0;

      for (final item in queue) {
        // حماية قطعية: التأكد من تطابق معرّف العنصر مع المستخدم الحالي
        if (item.userId != currentUserId) {
          continue;
        }

        // تحقق حي قبل الإرسال لمنع أي سباق عند تبديل المستخدم أثناء المعالجة
        final liveUserId = _currentUserId;
        if (liveUserId == null || liveUserId != currentUserId) {
          break;
        }

        // Drop items that have exceeded 24 hours to prevent stale retry loops
        final ageHours = now.difference(item.scannedAt).inHours;
        if (ageHours > 24) {
          resolvedIds.add(item.id);
          continue;
        }

        try {
          final response = await _client.functions.invoke(
            'smart-responder',
            body: {
              'qr_token': item.qrToken,
              'scanned_at': item.scannedAt.toUtc().toIso8601String(),
            },
          );

          final data = response.data is Map<String, dynamic>
              ? response.data as Map<String, dynamic>
              : <String, dynamic>{};

          if (data['success'] == true) {
            syncedCount++;
            resolvedIds.add(item.id);
          }
        } on FunctionException catch (fe) {
          final details = fe.details;
          if (details is Map && details['already_recorded'] == true) {
            syncedCount++;
            resolvedIds.add(item.id);
          } else if (fe.status == 400 || fe.status == 403) {
            resolvedIds.add(item.id);
          }
        } catch (_) {
          // Network connection error / offline -> Retain for subsequent sync
        }
      }

      // Race-condition safe: only remove resolved items from the fresh queue,
      // preserving any items that were newly enqueued while processing was in-flight.
      if (resolvedIds.isNotEmpty) {
        final freshQueue = await getQueue(currentUserId);
        freshQueue.removeWhere((item) => resolvedIds.contains(item.id));
        await _saveQueue(currentUserId, freshQueue);
      }

      return syncedCount;
    } finally {
      _isProcessing = false;
    }
  }
}
