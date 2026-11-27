import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum PasswordGateStatus { unknown, checking, clear, mustChange, error }

/// مصدر الحقيقة الوحيد لحالة إجبار تغيير كلمة المرور.
///
/// يُحقن [fetch] في الاختبارات؛ الافتراضي يستدعي
/// `get_my_password_state()` عبر جلسة Supabase الحالية.
class PasswordGate extends ChangeNotifier {
  PasswordGate({
    Future<bool> Function()? fetch,
    Duration timeout = const Duration(seconds: 10),
  })  : _fetch = fetch ?? _fetchFromServer,
        _timeout = timeout;

  final Future<bool> Function() _fetch;
  final Duration _timeout;
  PasswordGateStatus _status = PasswordGateStatus.unknown;
  Future<void>? _activeCheckFuture;
  DateTime? _lastCheckedAt;
  int _generation = 0;

  PasswordGateStatus get status => _status;
  bool get isFetching => _activeCheckFuture != null;
  Duration get timeout => _timeout;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  Future<void>? get activeCheckFuture => _activeCheckFuture;
  int get generation => _generation;

  static Future<bool> _fetchFromServer() async {
    final res = await Supabase.instance.client.rpc('get_my_password_state');
    return res == true;
  }

  /// فحص fail-closed: أي فشل يترك الحالة [error] فيحجب التطبيق خلف شاشة إعادة المحاولة.
  Future<void> check() async {
    final active = _activeCheckFuture;
    if (active != null) return active;

    final currentGen = _generation;
    final completer = Completer<void>();
    _activeCheckFuture = completer.future;

    unawaited(() async {
      _status = PasswordGateStatus.checking;
      notifyListeners();
      try {
        final mustChange = await _fetch().timeout(_timeout);
        if (currentGen == _generation) {
          _status = mustChange
              ? PasswordGateStatus.mustChange
              : PasswordGateStatus.clear;
          _lastCheckedAt = DateTime.now();
        }
      } catch (_) {
        if (currentGen == _generation) {
          _status = PasswordGateStatus.error;
        }
      } finally {
        if (currentGen == _generation) {
          _activeCheckFuture = null;
          notifyListeners();
        }
        if (!completer.isCompleted) completer.complete();
      }
    }());

    return completer.future;
  }

  /// إعادة فحص best-effort (عند عودة التطبيق للواجهة أو تجديد التوكن):
  /// - إذا كانت الحالة السابقة [error]، يُعاد الفحص تلقائياً للتعافي إذا استُعيدت الشبكة.
  /// - إذا كانت [clear]، فإن فشل الشبكة يحتفظ بـ [clear] بدل قفل المستخدم.
  Future<void> recheck() async {
    final active = _activeCheckFuture;
    if (active != null) return active;
    if (_status == PasswordGateStatus.unknown) {
      return;
    }

    final currentGen = _generation;
    final completer = Completer<void>();
    _activeCheckFuture = completer.future;

    unawaited(() async {
      try {
        final mustChange = await _fetch().timeout(_timeout);
        if (currentGen == _generation) {
          final next = mustChange
              ? PasswordGateStatus.mustChange
              : PasswordGateStatus.clear;
          _lastCheckedAt = DateTime.now();
          if (next != _status) {
            _status = next;
            notifyListeners();
          }
        }
      } catch (_) {
        // يُحتفظ بالحالة السابقة (لا نقفل المستخدم إذا كان clear، ولا نغير error إذا فشل)
      } finally {
        if (currentGen == _generation) {
          _activeCheckFuture = null;
        }
        if (!completer.isCompleted) completer.complete();
      }
    }());

    return completer.future;
  }

  /// يضمن أن حالة البوابة محدثة ضمن [maxAge] ومقيدة بمهلة قصيرة [timeout].
  ///
  /// - إذا كان هناك فحص جارٍ حالياً، ينتظر نفس الـ [Future] الجاري مقيداً بمهلة [timeout].
  /// - إذا كانت الحالة حديثة ضمن [maxAge] ومستقرة ([clear] أو [mustChange])، يعود فوراً.
  /// - إذا كانت الحالة [unknown]، يستدعي [check] (لأن [recheck] تتجاهل unknown) وينتظر نفس الـ Future.
  /// - في سائر الحالات، يستدعي [recheck] وينتظر نفس الـ Future مقيداً بالمهلة.
  Future<void> ensureFresh({
    Duration maxAge = const Duration(minutes: 5),
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final active = _activeCheckFuture;
    if (active != null) {
      try {
        await active.timeout(timeout);
      } catch (_) {
        // حماية المهلة لمنع تعليق النقر
      }
      return;
    }

    final last = _lastCheckedAt;
    final isFresh = last != null && DateTime.now().difference(last) < maxAge;
    if (isFresh &&
        (_status == PasswordGateStatus.clear ||
            _status == PasswordGateStatus.mustChange)) {
      return;
    }

    final call =
        (_status == PasswordGateStatus.unknown) ? check() : recheck();
    try {
      await call.timeout(timeout);
    } catch (_) {
      // حماية المهلة
    }
  }

  /// يُستدعى فقط بعد نجاح `complete_password_change()`.
  void markCleared() {
    _status = PasswordGateStatus.clear;
    _lastCheckedAt = DateTime.now();
    notifyListeners();
  }

  void reset() {
    _generation++;
    _activeCheckFuture = null;
    _lastCheckedAt = null;
    if (_status == PasswordGateStatus.unknown) return;
    _status = PasswordGateStatus.unknown;
    notifyListeners();
  }
}

const passwordRouteIntro = '/intro';
const passwordRouteLogin = '/login';
const passwordRouteCheck = '/password-check';
const passwordRouteChange = '/change-password';
const passwordRouteHome = '/home';

/// المسارات الداخلية المسموح التوجيه إليها بعد اجتياز الفحص لمنع التحويل المفتوح.
const allowedInternalRedirectRoutes = <String>{
  passwordRouteHome,
  '/qr-scanner',
  '/courses',
  '/course-materials',
  '/payments',
  '/account-statement',
  '/surveys',
  '/survey-form',
};

bool isAllowedInternalRoute(String? route) {
  if (route == null || route.isEmpty) return false;
  final uri = Uri.tryParse(route);
  if (uri == null) return false;
  if (uri.hasScheme || uri.hasAuthority) return false;
  return allowedInternalRedirectRoutes.contains(uri.path);
}

String resolveSafeNextRoute(String? next) {
  if (isAllowedInternalRoute(next)) {
    return next!;
  }
  return passwordRouteHome;
}

/// منطق التوجيه النقي — قابل للاختبار بلا Supabase.
///
/// يجب أن تطابق الثوابت أعلاه مسارات [AppRouter].
String? resolveAuthRedirect({
  required String location,
  required bool hasSession,
  required String? role,
  required bool hasSeenIntro,
  required PasswordGateStatus passwordStatus,
  String? next,
}) {
  final uri = Uri.tryParse(location);
  final path = uri?.path ?? location;
  final effectiveNext = next ?? uri?.queryParameters['next'];

  final isIntro = path == passwordRouteIntro;
  final isLogin = path == passwordRouteLogin;
  final isCheck = path == passwordRouteCheck;
  final isChange = path == passwordRouteChange;

  if (!hasSeenIntro && !hasSession) {
    return isIntro ? null : passwordRouteIntro;
  }
  if (isIntro) {
    return hasSession ? passwordRouteHome : passwordRouteLogin;
  }
  if (!hasSession) {
    return isLogin ? null : passwordRouteLogin;
  }
  if (role == 'admin' || role == 'reception') {
    // الشاشة/الراوتر يعالجان تسجيل الخروج لهذا الدور
    return passwordRouteLogin;
  }

  switch (passwordStatus) {
    case PasswordGateStatus.unknown:
    case PasswordGateStatus.checking:
    case PasswordGateStatus.error:
      if (isCheck) return null;
      if (path != passwordRouteHome && isAllowedInternalRoute(location)) {
        return '$passwordRouteCheck?next=${Uri.encodeComponent(location)}';
      }
      return passwordRouteCheck;
    case PasswordGateStatus.mustChange:
      return isChange ? null : passwordRouteChange;
    case PasswordGateStatus.clear:
      if (isLogin || isChange) return passwordRouteHome;
      if (isCheck) {
        return resolveSafeNextRoute(effectiveNext);
      }
      return null;
  }
}
