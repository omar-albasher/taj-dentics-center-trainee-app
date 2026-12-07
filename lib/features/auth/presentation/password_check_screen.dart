import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/utils/responsive.dart';
import '../domain/password_gate.dart';

/// شاشة حجب fail-closed: تظهر لأي جلسة مجهولة الحالة أو عند فشل الفحص،
/// فلا يمكن الوصول لأي مسار آخر قبل معرفة حالة كلمة المرور.
class PasswordCheckScreen extends StatefulWidget {
  const PasswordCheckScreen({super.key, this.gate, this.next});

  final PasswordGate? gate;
  final String? next;

  @override
  State<PasswordCheckScreen> createState() => _PasswordCheckScreenState();
}

class _PasswordCheckScreenState extends State<PasswordCheckScreen> {
  late final PasswordGate _gate = widget.gate ?? AppRouter.gate;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _gate.addListener(_onGateChanged);
    // مؤجَّل بعد الإطار الأول: إشعار المزامنة أثناء البناء يدفع الراوتر
    // (refreshListenable) إلى تحديث نفسه داخل البناء فيُطلق استثناء Flutter.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_gate.status == PasswordGateStatus.unknown) {
        _gate.check();
      }
      _applyStatus();
    });
  }

  @override
  void dispose() {
    _gate.removeListener(_onGateChanged);
    super.dispose();
  }

  void _onGateChanged() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyStatus());
  }

  void _applyStatus() {
    if (!mounted || _navigated) return;
    switch (_gate.status) {
      case PasswordGateStatus.clear:
        _navigated = true;
        final nextParam = widget.next ??
            (mounted ? GoRouterState.of(context).uri.queryParameters['next'] : null);
        final target = resolveSafeNextRoute(nextParam);
        if (target == AppRouter.home) {
          context.go(AppRouter.home);
        } else {
          context.go(AppRouter.home);
          context.push(target);
        }
      case PasswordGateStatus.mustChange:
        _navigated = true;
        context.go(AppRouter.changePassword);
      case PasswordGateStatus.unknown:
      case PasswordGateStatus.checking:
      case PasswordGateStatus.error:
        setState(() {});
    }
  }

  Future<void> _logout() async {
    try {
      await NotificationService.instance.unregisterDeviceToken();
    } catch (_) {
      // لا نمنع الخروج بسبب تعذر إزالة التوكن
    }
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final isError = _gate.status == PasswordGateStatus.error;
    final isChecking = _gate.status == PasswordGateStatus.checking ||
        _gate.status == PasswordGateStatus.unknown;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1A4A38), Color(0xFF2A2A2A), Color(0xFF1A1A1A)],
              stops: [0.0, 0.5, 1.0],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: Responsive.pagePadding(context),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isError ? Icons.wifi_off : Icons.verified_user_outlined,
                      color: AppColors.gold,
                      size: Responsive.iconSize(context, 64),
                    ),
                    SizedBox(height: Responsive.spacing(context, 16)),
                    if (isChecking) ...[
                      const CircularProgressIndicator(color: AppColors.gold),
                      SizedBox(height: Responsive.spacing(context, 16)),
                      Text(
                        'جارٍ التحقق من حالة كلمة المرور...',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontFamily: 'Cairo',
                          fontSize: Responsive.fontSize(context, 14),
                        ),
                      ),
                      SizedBox(height: Responsive.spacing(context, 20)),
                      TextButton(
                        onPressed: _logout,
                        child: const Text(
                          'تسجيل الخروج',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ] else if (isError) ...[
                      Text(
                        'تعذر التحقق من حالة كلمة المرور',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: Responsive.fontSize(context, 16),
                        ),
                      ),
                      SizedBox(height: Responsive.spacing(context, 8)),
                      Text(
                        'تحقق من اتصالك بالإنترنت ثم أعد المحاولة. لا يمكن استخدام التطبيق قبل إتمام هذا التحقق.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontFamily: 'Cairo',
                          fontSize: Responsive.fontSize(context, 13),
                          height: 1.5,
                        ),
                      ),
                      SizedBox(height: Responsive.spacing(context, 24)),
                      SizedBox(
                        width: double.infinity,
                        height: Responsive.buttonHeight(context),
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.refresh, color: Colors.black),
                          label: const Text(
                            'إعادة المحاولة',
                            style: TextStyle(fontFamily: 'Cairo'),
                          ),
                          onPressed: _gate.isFetching ? null : _gate.check,
                        ),
                      ),
                      SizedBox(height: Responsive.spacing(context, 8)),
                      TextButton(
                        onPressed: _logout,
                        child: const Text(
                          'تسجيل الخروج',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
