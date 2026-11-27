import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum PasswordGateStatus { unknown, checking, clear, mustChange, error }

/// مصدر الحقيقة الوحيد لحالة إجبار تغيير كلمة المرور.
///
/// يُحقن [fetch] في الاختبارات؛ الافتراضي يستدعي
/// `get_my_password_state()` عبر جلسة Supabase الحالية.
class PasswordGate extends ChangeNotifier {
  PasswordGate({Future<bool> Function()? fetch})
      : _fetch = fetch ?? _fetchFromServer;

  final Future<bool> Function() _fetch;
  PasswordGateStatus _status = PasswordGateStatus.unknown;
  bool _inFlight = false;

  PasswordGateStatus get status => _status;
  bool get isFetching => _inFlight;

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
      final mustChange = await _fetch();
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

  /// إعادة فحص best-effort (عند عودة التطبيق للواجهة): فشل الشبكة
  /// يحتفظ بآخر حالة معروفة بدل قفل المستخدم في منتصف استخدامه.
  Future<void> recheck() async {
    if (_inFlight ||
        _status == PasswordGateStatus.unknown ||
        _status == PasswordGateStatus.error) {
      return;
    }
    try {
      final mustChange = await _fetch();
      final next = mustChange
          ? PasswordGateStatus.mustChange
          : PasswordGateStatus.clear;
      if (next != _status) {
        _status = next;
        notifyListeners();
      }
    } catch (_) {
      // يُحتفظ بالحالة السابقة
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

/// منطق التوجيه النقي — قابل للاختبار بلا Supabase.
///
/// يجب أن تطابق الثوابت أعلاه مسارات [AppRouter].
String? resolveAuthRedirect({
  required String location,
  required bool hasSession,
  required String? role,
  required bool hasSeenIntro,
  required PasswordGateStatus passwordStatus,
}) {
  final isIntro = location == passwordRouteIntro;
  final isLogin = location == passwordRouteLogin;
  final isCheck = location == passwordRouteCheck;
  final isChange = location == passwordRouteChange;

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
      return isCheck ? null : passwordRouteCheck;
    case PasswordGateStatus.mustChange:
      return isChange ? null : passwordRouteChange;
    case PasswordGateStatus.clear:
      if (isLogin || isCheck || isChange) return passwordRouteHome;
      return null;
  }
}
