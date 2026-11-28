import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/constants/app_constants.dart';
import 'core/services/notification_service.dart';
import 'features/splash/presentation/splash_overlay.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: AppConstants.supabaseUrl,
    anonKey: AppConstants.supabaseAnonKey,
  );

  await NotificationService.instance.initialize();
  if (Supabase.instance.client.auth.currentSession != null) {
    NotificationService.instance.registerDeviceToken();
  }

  final prefs = await SharedPreferences.getInstance();
  AppRouter.hasSeenIntro = prefs.getBool('intro_seen') ?? false;

  runApp(
    const ProviderScope(
      child: App(
        splashDuration: Duration(milliseconds: 1150),
      ),
    ),
  );
}

class App extends StatefulWidget {
  const App({
    super.key,
    this.splashDuration = Duration.zero,
  });

  final Duration splashDuration;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // إعادة فحص best-effort عند العودة: تعكس أي إجبار جديد من الخادم.
    if (state == AppLifecycleState.resumed) {
      AppRouter.gate.ensureFresh(maxAge: Duration.zero);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Taj Dentics',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      locale: const Locale('ar'),
      supportedLocales: const [
        Locale('ar'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => SplashOverlay(
        duration: widget.splashDuration,
        child: child ?? const SizedBox.shrink(),
      ),
      routerConfig: AppRouter.router,
    );
  }
}
