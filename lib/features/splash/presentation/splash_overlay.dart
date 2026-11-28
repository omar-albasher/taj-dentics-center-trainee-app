import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

/// طبقة عرض افتتاحية (Splash Overlay) فاخرة ومستقلة تعمل فوق واجهة التطبيق
/// دون تعديل الراوتر أو منطق التوجيه الأمني.
///
/// عند [duration] == [Duration.zero]، تُرجع [child] مباشرة بلا أي مؤقتات أو أنيميشن (حماية الاختبارات).
/// عند [duration] > [Duration.zero]، تعرض شاشة الهوية الفخمة لتاج دينتكس ثم تتلاشى بهدوء وتُزال من الشجرة.
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({
    super.key,
    required this.child,
    this.duration = Duration.zero,
  });

  final Widget child;
  final Duration duration;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay>
    with TickerProviderStateMixin {
  late bool _isDismissed;
  AnimationController? _entranceController;
  AnimationController? _exitController;
  Animation<double>? _scaleAnimation;
  Animation<double>? _fadeAnimation;
  Animation<double>? _exitFade;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _isDismissed = widget.duration == Duration.zero;

    if (!_isDismissed) {
      _entranceController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      );

      _exitController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 250),
      );

      _scaleAnimation = Tween<double>(begin: 0.92, end: 1.0).animate(
        CurvedAnimation(
          parent: _entranceController!,
          curve: Curves.easeOutCubic,
        ),
      );

      _fadeAnimation = CurvedAnimation(
        parent: _entranceController!,
        curve: Curves.easeIn,
      );

      _exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(
        CurvedAnimation(
          parent: _exitController!,
          curve: Curves.easeOut,
        ),
      );

      _entranceController!.forward();

      _dismissTimer = Timer(widget.duration, () {
        if (!mounted) return;
        _exitController?.forward().then((_) {
          if (mounted) {
            setState(() => _isDismissed = true);
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _entranceController?.dispose();
    _exitController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isDismissed || widget.duration == Duration.zero) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // التطبيق الحقيقي يبنى تحته في الخلفية دون تعطيل لجلسة المستخدم
        widget.child,

        // طبقة العرض الافتتاحية مع حجب النقرات العرضية أثناء العرض
        FadeTransition(
          opacity: _exitFade!,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AbsorbPointer(
              absorbing: !_isDismissed,
              child: ExcludeSemantics(
                excluding: _isDismissed,
                child: _buildSplashContent(context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSplashContent(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.0, -0.1),
            radius: 1.15,
            colors: [
              Color(0xFF0F3D2E), // هالة الزمردي الملكي الخافتة في المركز
              Color(0xFF0A1812), // تدرج انتقالي ناعم
              Color(0xFF0A0A0A), // الأسود الغائر الفاخر للهوية
            ],
            stops: [0.0, 0.55, 1.0],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: _entranceController!,
              builder: (context, _) {
                return FadeTransition(
                  opacity: _fadeAnimation!,
                  child: ScaleTransition(
                    scale: _scaleAnimation!,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // شعار تاج مع توهج ذهبي خافت وناعم بالخلفية
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.gold.withValues(alpha: 0.18),
                                blurRadius: 40,
                                spreadRadius: 8,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/images/Untitled-1.png',
                            height: 125,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.workspace_premium,
                              size: 80,
                              color: AppColors.gold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        // اسم المركز الرسمي بالعربية بخط Cairo الفاخر
                        const Text(
                          'مركز تاج للتعويضات السنية',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // الهوية الأكاديمية بالإنجليزية مع لمسة ذهبية
                        Text(
                          'TAJ DENTICS CENTER — ACADEMY',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 2.2,
                            color: AppColors.gold.withValues(alpha: 0.95),
                          ),
                        ),
                        const SizedBox(height: 38),

                        // مؤشر خطي ذهبي نحيف فائق الأناقة
                        SizedBox(
                          width: 36,
                          height: 2,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(1),
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.gold.withValues(alpha: 0.1),
                                  AppColors.gold,
                                  AppColors.gold.withValues(alpha: 0.1),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
