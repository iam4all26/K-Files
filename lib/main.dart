import 'package:flutter/material.dart';

import 'core/api.dart';
import 'core/app_lock.dart';
import 'core/storage.dart';
import 'screens/lock_screen.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'ui/theme.dart';

final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
final ValueNotifier<ThemeMode> themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
bool _leavingToLogin = false;

void resetAuthGuard() => _leavingToLogin = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    themeMode.value = await Prefs.theme();
  } catch (_) {}
  try {
    await AppLock.I.load();
  } catch (_) {}
  ApiClient.I.onAuthLost = () {
    if (_leavingToLogin) return;
    _leavingToLogin = true;
    navKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen(expired: true)),
      (route) => false,
    );
  };
  runApp(const KFilesApp());
}

class KFilesApp extends StatelessWidget {
  const KFilesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (_, mode, __) => MaterialApp(
        title: 'K-Files',
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          // The phone's text-size setting can only make the app smaller, never bigger, and everything is 7% smaller than before.
          final system = (mq.textScaler.scale(100) / 100).clamp(0.8, 1.0).toDouble();
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(system * 0.93)),
            child: AppLockGate(child: child ?? const SizedBox.shrink()),
          );
        },
        home: const SplashScreen(),
      ),
    );
  }
}
