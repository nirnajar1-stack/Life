import 'package:flutter/material.dart';

import '../../../core/shell/app_shell.dart';
import 'screens/health_library_screen.dart';
import 'screens/health_targets_screen.dart';
import 'screens/health_telegram_screen.dart';
import 'screens/health_today_screen.dart';

class HealthRoutes {
  const HealthRoutes._();

  static const today = '/health';
  static const library = '/health/library';
  static const targets = '/health/targets';
  static const telegram = '/health/telegram';

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case '/':
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const AppShell(),
        );
      case today:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthTodayScreen(),
        );
      case library:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthLibraryScreen(),
        );
      case targets:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthTargetsScreen(),
        );
      case telegram:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthTelegramScreen(),
        );
    }
    return null;
  }
}
