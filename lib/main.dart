import 'package:flutter/material.dart';

import 'core/api.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'ui/theme.dart';

final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
bool _leavingToLogin = false;

void resetAuthGuard() => _leavingToLogin = false;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
    return MaterialApp(
      title: 'K-Files',
      navigatorKey: navKey,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const SplashScreen(),
    );
  }
}
