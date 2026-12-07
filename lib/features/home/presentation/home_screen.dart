import '../../../core/services/notification_service.dart';
import '../../../core/services/survey_badge_events.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/trainee_session.dart';
import '../../../core/utils/responsive.dart';
import '../data/home_repository.dart';
import '../../attendance/data/attendance_queue_service.dart';
import '../../surveys/data/surveys_repository.dart';
import 'widgets/next_session_card.dart';

class HomeScreen extends StatefulWidget {
  final Future<TraineeProfile?> Function()? profileLoader;
  final Future<Map<String, dynamic>> Function()? statsLoader;
  final Future<Map<String, dynamic>?> Function()? nextSessionLoader;
  final Future<int> Function()? pendingSurveysLoader;
  final TraineeProfile? initialProfile;
  final bool enableBackgroundServices;

  const HomeScreen({
    super.key,
    this.profileLoader,
    this.statsLoader,
    this.nextSessionLoader,
    this.pendingSurveysLoader,
    this.initialProfile,
    this.enableBackgroundServices = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  HomeRepository? _homeRepoInstance;
  HomeRepository get _homeRepo => _homeRepoInstance ??= HomeRepository();
  SurveysRepository? _surveysRepoInstance;
  SurveysRepository get _surveysRepo =>
      _surveysRepoInstance ??= SurveysRepository();
  late Future<TraineeProfile?> _profileFuture;
  late Future<Map<String, dynamic>> _statsFuture;
  late Future<Map<String, dynamic>?> _nextSessionFuture;
  late Future<int> _pendingSurveysFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SurveyBadgeEvents.instance.addListener(_onSurveyBadgeChanged);
    _loadData();
    if (widget.enableBackgroundServices) {
      AttendanceQueueService.instance.startPeriodicSync();
      NotificationService.instance.registerDeviceToken();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SurveyBadgeEvents.instance.removeListener(_onSurveyBadgeChanged);
    if (widget.enableBackgroundServices) {
      AttendanceQueueService.instance.stopPeriodicSync();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshPendingSurveys();
    }
  }

  void _onSurveyBadgeChanged() {
    if (!mounted) return;
    _refreshPendingSurveys();
  }

  Future<int> _loadPendingSurveysCount() async {
    if (widget.pendingSurveysLoader != null) {
      return widget.pendingSurveysLoader!();
    }
    try {
      return await _surveysRepo.getPendingSurveysCount();
    } catch (_) {
      return 0;
    }
  }

  void _refreshPendingSurveys() {
    setState(() {
      _pendingSurveysFuture = _loadPendingSurveysCount();
    });
  }

  void _loadData() {
    _profileFuture =
        (widget.profileLoader ?? () => TraineeSession.instance.getProfile())();
    _statsFuture = (widget.statsLoader ?? () => _homeRepo.getHomeStats())();
    _nextSessionFuture =
        (widget.nextSessionLoader ?? () => _homeRepo.getNextSession())();
    _pendingSurveysFuture = _loadPendingSurveysCount();
  }

  Future<void> _refresh() async {
    setState(() {
      _loadData();
    });
    await Future.wait([
      _profileFuture,
      _statsFuture,
      _nextSessionFuture,
      _pendingSurveysFuture,
    ]);
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBg,
        title: const Text(
          'تسجيل الخروج',
          style: TextStyle(color: AppColors.gold, fontFamily: 'Cairo'),
        ),
        content: const Text(
          'هل أنت متأكد من رغبتك في تسجيل الخروج؟',
          style: TextStyle(color: AppColors.textPrimary, fontFamily: 'Cairo'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'إلغاء',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontFamily: 'Cairo',
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('خروج', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      try {
        await NotificationService.instance.unregisterDeviceToken();
        await Supabase.instance.client.auth.signOut();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('حدث خطأ أثناء تسجيل الخروج'),
              backgroundColor: AppColors.error,
            ),
          );
        }
      }
    }
  }

  Widget _buildHeader(BuildContext context) {
    User? user;
    try {
      user = Supabase.instance.client.auth.currentUser;
    } catch (_) {
      // Ignored in isolated widget tests where Supabase is not initialized
    }
    // Initial synchronous fallback from injected profile, cached session, or auth metadata
    final initialName =
        widget.initialProfile?.fullName ??
        TraineeSession.instance.cachedFullName ??
        (user?.userMetadata?['full_name'] as String?)?.trim();
    final initialCode =
        widget.initialProfile?.traineeCode ??
        TraineeSession.instance.cachedTraineeCode;

    return FutureBuilder<TraineeProfile?>(
      future: _profileFuture,
      initialData:
          widget.initialProfile ??
          TraineeSession.instance.cachedProfile ??
          (initialName != null
              ? TraineeProfile(
                  id: '',
                  fullName: initialName,
                  traineeCode: initialCode,
                )
              : null),
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final fullName = profile?.fullName ?? initialName;
        final traineeCode = profile?.traineeCode ?? initialCode;
        final hasName = fullName != null && fullName.isNotEmpty;

        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF163E30), // Emerald
                Color(0xFF102B21),
                Color(0xFF0A0A0A), // Smooth transition to dark body
              ],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.spacing(context, 16),
                Responsive.spacing(context, 14),
                Responsive.spacing(context, 16),
                Responsive.spacing(context, 16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. CENTERED LARGE PROMINENT LOGO
                  Center(
                    child: Image.asset(
                      'assets/images/Untitled-1.png',
                      height: Responsive.spacing(context, 135),
                      fit: BoxFit.contain,
                    ),
                  ),

                  SizedBox(height: Responsive.spacing(context, 6)),

                  // 2. STUDENT IDENTITY CONTAINER (Clean & Spacious)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: Responsive.spacing(context, 14),
                      vertical: Responsive.spacing(context, 12),
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.gold.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Greeting and Name
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'مرحباً بك مجدداً 👋',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.silver,
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                hasName ? fullName : 'متدرب مركز تاج',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: Responsive.fontSize(context, 17),
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                        ),

                        if (traineeCode != null && traineeCode.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppColors.gold.withValues(alpha: 0.5),
                                width: 1,
                              ),
                            ),
                            child: Text(
                              '#$traineeCode',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.gold,
                                fontFamily: 'Cairo',
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatsRow(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _statsFuture,
      builder: (context, snapshot) {
        final stats = snapshot.data;
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final hasError = snapshot.hasError;

        return Row(
          children: [
            Expanded(
              child: _StatCard(
                title: 'الحضور',
                value: loading
                    ? '...'
                    : hasError
                    ? '-'
                    : '${stats?['avg_attendance'] ?? 0}%',
                icon: Icons.check_circle_outline,
                color: AppColors.success,
              ),
            ),
            SizedBox(width: Responsive.spacing(context, 10)),
            Expanded(
              child: _StatCard(
                title: 'المدفوعات',
                value: loading
                    ? '...'
                    : hasError
                    ? '-'
                    : '${stats?['payment_status'] ?? '-'}',
                icon: Icons.payment_outlined,
                color: AppColors.warning,
              ),
            ),
            SizedBox(width: Responsive.spacing(context, 10)),
            Expanded(
              child: _StatCard(
                title: 'الكورسات',
                value: loading
                    ? '...'
                    : hasError
                    ? '-'
                    : '${stats?['courses_count'] ?? 0}',
                icon: Icons.school_outlined,
                color: AppColors.gold,
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildServicesListChildren(BuildContext context) {
    return [
      // Unlinked account warning if applicable
      FutureBuilder<Map<String, dynamic>>(
        future: _statsFuture,
        builder: (context, snapshot) {
          final isUnlinked = snapshot.data?['is_unlinked'] == true;
          if (!isUnlinked) return const SizedBox.shrink();
          return Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.warning),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: AppColors.warning, size: 24),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'حسابك قيد التفعيل. يُرجى مراجعة إدارة المركز لربط ملفك التدريبي.',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),

      // Next Session Card (Phase A4)
      FutureBuilder<Map<String, dynamic>?>(
        future: _nextSessionFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const NextSessionCard(session: null, isLoading: true);
          }
          if (snapshot.hasError || !snapshot.hasData || snapshot.data == null) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: NextSessionCard(session: snapshot.data),
          );
        },
      ),

      // Menu Items
      _MenuItem(
        data: _MenuItemData(
          icon: Icons.qr_code_scanner,
          title: AppStrings.scanQr,
          subtitle: 'سجّل حضورك بمسح الرمز',
          color: AppColors.gold,
          onTap: () => context.push(AppRouter.qrScanner),
        ),
      ),
      SizedBox(height: Responsive.spacing(context, 12)),
      _MenuItem(
        data: _MenuItemData(
          icon: Icons.school_outlined,
          title: AppStrings.myCourses,
          subtitle: 'تابع تقدمك الأكاديمي',
          color: AppColors.darkGreen,
          onTap: () => context.push(AppRouter.courses),
        ),
      ),
      SizedBox(height: Responsive.spacing(context, 12)),
      _MenuItem(
        data: _MenuItemData(
          icon: Icons.payment_outlined,
          title: AppStrings.payments,
          subtitle: 'حالة مدفوعاتك',
          color: const Color(0xFF8A8A8A),
          onTap: () => context.push(AppRouter.payments),
        ),
      ),
      SizedBox(height: Responsive.spacing(context, 12)),
      FutureBuilder<int>(
        future: _pendingSurveysFuture,
        initialData: 0,
        builder: (context, snapshot) {
          final pendingCount = snapshot.data ?? 0;
          return _MenuItem(
            data: _MenuItemData(
              icon: Icons.assignment_outlined,
              title: AppStrings.surveys,
              subtitle: pendingCount > 0
                  ? 'لديك $pendingCount استبيان بانتظار إجابتك'
                  : 'استبيانات الجلسات',
              color: AppColors.gold,
              badgeCount: pendingCount,
              onTap: () async {
                await context.push(AppRouter.surveys);
                if (mounted) _refreshPendingSurveys();
              },
            ),
          );
        },
      ),
      SizedBox(height: Responsive.spacing(context, 12)),
      _MenuItem(
        data: _MenuItemData(
          icon: Icons.logout,
          title: 'تسجيل الخروج من الحساب',
          subtitle: 'إنهاء الجلسة والعودة لشاشة الدخول',
          color: AppColors.error,
          onTap: _confirmLogout,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final availableHeight =
        media.size.height - media.padding.top - media.padding.bottom;
    final textScale = media.textScaler.scale(1.0);
    final logoH = Responsive.spacing(context, 135);
    final estimatedPinnedHeight =
        logoH + 250 + (textScale - 1.0).clamp(0.0, 3.0) * 140;
    // Fall back to full-page scrolling on landscape / short screens or large
    // accessibility font scales where a fixed top block would crowd or overflow.
    final isCompactHeight = availableHeight < estimatedPinnedHeight + 180;

    if (isCompactHeight) {
      // Defensive fallback for landscape / short viewports: everything scrolls to prevent RenderFlex overflow
      return Scaffold(
        backgroundColor: AppColors.background,
        body: RefreshIndicator(
          color: AppColors.gold,
          onRefresh: _refresh,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _buildHeader(context),
              Padding(
                padding: Responsive.pagePadding(context).copyWith(
                  top: Responsive.spacing(context, 10),
                  bottom: Responsive.spacing(context, 24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStatsRow(context),
                    SizedBox(height: Responsive.spacing(context, 12)),
                    Text(
                      'الخدمات',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 18),
                        fontWeight: FontWeight.w700,
                        color: AppColors.gold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                    SizedBox(height: Responsive.spacing(context, 10)),
                    ..._buildServicesListChildren(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Standard portrait layout: fixed header & stats, scrollable services list
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // 1. FIXED TOP SECTION (Centered Logo & Student Card)
          _buildHeader(context),

          // 2. FIXED STATS & SECTION TITLE (Stats Row + "الخدمات")
          Padding(
            padding: Responsive.pagePadding(context).copyWith(
              top: Responsive.spacing(context, 10),
              bottom: Responsive.spacing(context, 6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildStatsRow(context),
                SizedBox(height: Responsive.spacing(context, 12)),
                Text(
                  'الخدمات',
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 18),
                    fontWeight: FontWeight.w700,
                    color: AppColors.gold,
                    fontFamily: 'Cairo',
                  ),
                ),
              ],
            ),
          ),

          // 3. SCROLLABLE SERVICES LIST (Only below "الخدمات" scrolls)
          Expanded(
            child: RefreshIndicator(
              color: AppColors.gold,
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: Responsive.pagePadding(context).copyWith(
                  top: Responsive.spacing(context, 4),
                  bottom: Responsive.spacing(context, 24),
                ),
                children: _buildServicesListChildren(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.spacing(context, 8),
        vertical: Responsive.spacing(context, 12),
      ),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.divider.withValues(alpha: 0.8),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: Responsive.iconSize(context, 22)),
          SizedBox(height: Responsive.spacing(context, 6)),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 13),
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFamily: 'Cairo',
            ),
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 11),
              color: AppColors.textSecondary,
              fontFamily: 'Cairo',
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuItemData {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final int badgeCount;
  final VoidCallback onTap;

  _MenuItemData({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    this.badgeCount = 0,
    required this.onTap,
  });
}

class _MenuItem extends StatelessWidget {
  final _MenuItemData data;

  const _MenuItem({required this.data});

  @override
  Widget build(BuildContext context) {
    final hasBadge = data.badgeCount > 0;
    final badgeLabel = data.badgeCount > 9 ? '9+' : '${data.badgeCount}';

    return InkWell(
      onTap: data.onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.all(Responsive.spacing(context, 18)),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasBadge
                ? AppColors.error.withValues(alpha: 0.6)
                : AppColors.divider,
          ),
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: EdgeInsets.all(Responsive.spacing(context, 12)),
                  decoration: BoxDecoration(
                    color: data.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    data.icon,
                    color: data.color,
                    size: Responsive.iconSize(context, 26),
                  ),
                ),
                if (hasBadge)
                  Positioned(
                    top: -3,
                    right: -3,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: AppColors.error,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.cardBg,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(width: Responsive.spacing(context, 16)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.title,
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 15),
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  Text(
                    data.subtitle,
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 12),
                      color:
                          hasBadge ? AppColors.error : AppColors.textSecondary,
                      fontWeight: hasBadge ? FontWeight.w600 : FontWeight.normal,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ],
              ),
            ),
            if (hasBadge) ...[
              Container(
                key: const Key('surveys_pending_badge'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badgeLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Icon(
              Icons.arrow_forward_ios,
              color: AppColors.gold,
              size: Responsive.iconSize(context, 14),
            ),
          ],
        ),
      ),
    );
  }
}
