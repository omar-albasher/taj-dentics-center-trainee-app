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
  bool _inFlight = false;

  PasswordGateStatus get status => _status;
  bool get isFetching => _inFlight;
  Duration get timeout => _timeout;

  static Future<bool> _fetchFromServer() async {
    final res = await Supabase.instance.client.rpc('get_my_password_state');
    return res == true;
  }

  /// فحص fail-closed: أي فشل يترك الحالة [error] فيحجب التطبيق خلف شاشة إعادة المحاولة.
  Future<void> check() async {
    if (_inFlight) return;
    _inFlight = true;
    _status = PasswordGateStatus.checking;
    notifyListeners();
    try {
      final mustChange = await _fetch().timeout(_timeout);
      _status = mustChange
          ? PasswordGateStatus.mustChange
          : PasswordGateStatus.clear;
    } catch (_) {
      _status = PasswordGateStatus.error;
    } finally {
      _inFlight = false;
      notifyListeners();
    }
  }

  /// إعادة فحص best-effort (عند عودة التطبيق للواجهة أو تجديد التوكن):
  /// - إذا كانت الحالة السابقة [error]، يُعاد الفحص تلقائياً للتعافي إذا استُعيدت الشبكة.
  /// - إذا كانت [clear]، فإن فشل الشبكة يحتفظ بـ [clear] بدل قفل المستخدم.
  Future<void> recheck() async {
    if (_inFlight || _status == PasswordGateStatus.unknown) {
      return;
    }
    _inFlight = true;
    try {
      final mustChange = await _fetch().timeout(_timeout);
      final next = mustChange
          ? PasswordGateStatus.mustChange
          : PasswordGateStatus.clear;
      if (next != _status) {
        _status = next;
        notifyListeners();
      }
    } catch (_) {
      // يُحتفظ بالحالة السابقة (لا نقفل المستخدم إذا كان clear، ولا نغير error إذا فشل)
    } finally {
      _inFlight = false;
    }
  }

  /// يُستدعى فقط بعد نجاح `complete_password_change()`.
  void markCleared() {
    _status = PasswordGateStatus.clear;
    notifyListeners();
  }

  void reset() {
    if (_status == PasswordGateStatus.unknown && !_inFlight) return;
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
