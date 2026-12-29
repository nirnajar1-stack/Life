import 'package:flutter/material.dart';

import '../../../core/shell/app_shell.dart';
import 'widgets/health_ui.dart';
import 'screens/health_targets_screen.dart';
import 'screens/health_telegram_screen.dart';
import 'screens/health_today_screen.dart';

class HealthRoutes {
  const HealthRoutes._();

  static const today = '/health';
  static const library = '/health/library';
  static const targets = '/health/targets';
  static const telegram = '/health/telegram';
  static const diary = '/health/diary';
  static const log = '/health/log';
  static const insights = '/health/insights';

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case '/':
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const AppShell(),
        );
      case today || diary || log || insights || library:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => HealthTodayScreen(initial: HealthArea.forRoute(settings.name)),
        );
      case targets:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthTheme(child: HealthTargetsScreen()),
        );
      case telegram:
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => const HealthTheme(child: HealthTelegramScreen()),
        );
    }
    return null;
  }
}
