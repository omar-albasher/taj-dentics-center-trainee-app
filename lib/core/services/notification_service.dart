import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/auth/domain/password_gate.dart';
import '../router/app_router.dart';
import 'survey_badge_events.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  debugPrint('Background message received: ${message.messageId}');
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'taj_reminders',
    'إشعارات مركز تاج دينتكس',
    description: 'إشعارات تذكير الجلسات والاستبيانات ومستحقات الدفع',
    importance: Importance.max,
    playSound: true,
  );

  bool _initialized = false;
  bool _firebaseAvailable = false;
  String? _currentToken;

  bool get isAvailable => _firebaseAvailable;

  Future<void> initialize() async {
    if (_initialized) return;

    // 1. Safe Firebase initialization
    try {
      await Firebase.initializeApp();
      _firebaseAvailable = true;
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      debugPrint('[NotificationService] Firebase initialized successfully');
    } catch (e) {
      debugPrint('[NotificationService] Firebase initialize failed: $e');
      _initialized = true;
      return;
    }

    // 2. Initialize Flutter Local Notifications for foreground banner
    const androidInit =
        AndroidInitializationSettings('@drawable/ic_notification');
    const initSettings = InitializationSettings(android: androidInit);

    await _localNotifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) {
          _handleNavigation(route: payload);
        }
      },
    );

    final androidImpl = _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(_channel);
    }

    // 3. Request permissions from user
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    // 4. Listen to standard FCM Token Refresh stream
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((token) {
      if (token.isNotEmpty) {
        _currentToken = token;
        _sendTokenToBackend(token);
      }
    });

    // 5. Foreground notifications handler
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final type = message.data['type']?.toString();
      final route = message.data['route']?.toString();
      final dispatchId = message.data['dispatch_id']?.toString();

      if (type == 'survey_reminder' ||
          route == AppRouter.surveys ||
          route == AppRouter.surveyForm ||
          (dispatchId != null && dispatchId.isNotEmpty)) {
        SurveyBadgeEvents.instance.notifyChanged();
      }

      final notification = message.notification;
      final android = message.notification?.android;

      if (notification != null && android != null && !kIsWeb) {
        final payload = resolveNotificationTarget(
              route: route ?? AppRouter.home,
              dispatchId: dispatchId,
              type: type,
            ) ??
            AppRouter.home;

        _localNotifications.show(
          id: notification.hashCode,
          title: notification.title,
          body: notification.body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _channel.id,
              _channel.name,
              channelDescription: _channel.description,
              importance: Importance.max,
              priority: Priority.high,
              icon: '@drawable/ic_notification',
              color: const Color(0xFFD4AF37),
            ),
          ),
          payload: payload,
        );
      }
    });

    // 6. Handle notification tap from background
    FirebaseMessaging.onMessageOpenedApp.listen(_handleRemoteMessageTap);

    // 7. Handle cold start notification tap
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleRemoteMessageTap(initialMessage);
      });
    }

    _initialized = true;
  }

  /// Register or refresh device FCM token with Supabase backend
  Future<void> registerDeviceToken() async {
    if (!_firebaseAvailable) return;

    try {
      final messaging = FirebaseMessaging.instance;
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _currentToken = token;
        await _sendTokenToBackend(token);
      }
    } catch (e) {
      debugPrint('[NotificationService] getToken failed: $e');
    }
  }

  /// Cleanly delete device token on logout with independent error isolation
  Future<void> unregisterDeviceToken() async {
    if (!_firebaseAvailable) return;

    // 1. Delete token from Supabase backend
    if (_currentToken != null) {
      try {
        final client = Supabase.instance.client;
        await client
            .from('user_fcm_tokens')
            .delete()
            .eq('fcm_token', _currentToken!);
        debugPrint('[NotificationService] Deleted token from Supabase backend');
      } catch (e) {
        debugPrint('[NotificationService] Failed to delete token from Supabase: $e');
      }
    }

    // 2. Invalidate token with Firebase independently (even if backend call failed)
    try {
      final messaging = FirebaseMessaging.instance;
      // ignore: deprecated_member_use
      await messaging.deleteToken();
      _currentToken = null;
      debugPrint('[NotificationService] FCM token cleanly deleted from Firebase SDK');
    } catch (e) {
      debugPrint('[NotificationService] Failed to deleteToken from Firebase SDK: $e');
    }
  }

  Future<void> _sendTokenToBackend(String fcmToken) async {
    final client = Supabase.instance.client;
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null) return;

    final deviceType = kIsWeb
        ? 'web'
        : (Platform.isAndroid ? 'android' : (Platform.isIOS ? 'ios' : 'android'));

    try {
      await client.rpc('register_fcm_token', params: {
        'p_fcm_token': fcmToken,
        'p_device_type': deviceType,
        'p_device_id': null,
      });
      debugPrint('[NotificationService] FCM token registered for user $currentUserId');
    } catch (e) {
      debugPrint('[NotificationService] Error saving token to Supabase: $e');
    }
  }

  Future<void> _handleRemoteMessageTap(RemoteMessage message) async {
    final route = message.data['route']?.toString();
    if (route == null || route.isEmpty) return;

    await _handleNavigation(
      route: route,
      dispatchId: message.data['dispatch_id']?.toString(),
      type: message.data['type']?.toString(),
    );
  }

  Future<void> _handleNavigation({
    required String route,
    String? dispatchId,
    String? type,
  }) async {
    await handleNotificationNavigation(
      route: route,
      dispatchId: dispatchId,
      type: type,
      gate: AppRouter.gate,
      router: AppRouter.router,
    );
  }
}

const allowedNotificationRoutes = <String>[
  '/home',
  '/payments',
  '/surveys',
  '/survey-form',
  '/courses',
  '/course-materials',
];

final _safeDispatchIdRegex = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

/// يبني مسار التوجيه الآمن من بيانات الإشعار مع دعم الفتح المباشر للاستبيان عبر dispatch_id.
String? resolveNotificationTarget({
  required String route,
  String? dispatchId,
  String? type,
  List<String> allowedRoutes = allowedNotificationRoutes,
}) {
  final uri = Uri.tryParse(route.trim());
  if (uri == null || uri.path.isEmpty || !allowedRoutes.contains(uri.path)) {
    return null;
  }

  final rawDispatchId =
      dispatchId?.trim() ?? uri.queryParameters['dispatch_id']?.trim();
  final hasValidDispatchId =
      rawDispatchId != null && _safeDispatchIdRegex.hasMatch(rawDispatchId);

  final isSurveyContext = type == 'survey_reminder' ||
      uri.path == AppRouter.surveys ||
      uri.path == AppRouter.surveyForm;

  if (hasValidDispatchId && isSurveyContext) {
    return Uri(
      path: AppRouter.surveyForm,
      queryParameters: {'dispatch_id': rawDispatchId},
    ).toString();
  }

  return uri.path;
}

/// قرار ما بعد الفحص والتوجيه — معزول ومتاح للاختبار المستقل دون الحاجة لـ Firebase.
Future<void> handleNotificationNavigation({
  required String route,
  required PasswordGate gate,
  required GoRouter router,
  String? dispatchId,
  String? type,
  Duration timeout = const Duration(seconds: 3),
  Duration maxAge = const Duration(minutes: 5),
  List<String> allowedRoutes = allowedNotificationRoutes,
}) async {
  final target = resolveNotificationTarget(
    route: route,
    dispatchId: dispatchId,
    type: type,
    allowedRoutes: allowedRoutes,
  );
  if (target == null) return;

  await gate.ensureFresh(
    maxAge: maxAge,
    timeout: timeout,
  );

  if (gate.status == PasswordGateStatus.clear && target != AppRouter.home) {
    router.go(AppRouter.home);
    router.push(target);
  } else {
    router.push(target);
  }
}
