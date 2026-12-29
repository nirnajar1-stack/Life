import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:life_app/features/health/data/models/health_extras.dart';
import 'package:life_app/features/health/domain/health_day.dart';
import 'package:life_app/core/auth/auth_providers.dart';
import 'package:life_app/features/health/data/models/health_today_summary.dart';
import 'package:life_app/features/health/domain/providers/health_providers.dart';
import 'package:life_app/features/health/presentation/health_routes.dart';
import 'package:life_app/features/health/presentation/screens/health_today_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'health_upgrade_test.dart' show food, meal, target;

void main() {
  test('web semantics host stays left-to-right on the RTL page', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('dir="rtl"'));
    expect(
      html,
      contains('flt-semantics-host flt-semantics'),
    );
    expect(html, contains('direction: ltr'));
  });

  setUpAll(() => initializeDateFormatting('he'));

  for (final size in const [Size(390, 844), Size(1440, 900)]) {
    testWidgets('all areas render without overflow at ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(withData: true));
      await tester.pumpAndSettle();
      expect(find.text('500'), findsWidgets);
      for (final area in ['diary', 'log', 'insights', 'library', 'today']) {
        await tester.tap(find.byKey(Key('health-nav-$area')));
        await tester.pumpAndSettle();

      }
    });
  }

  testWidgets('no target shows a prompt and no percentage', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('לא הוגדר יעד'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('settings and Telegram open their own routes', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('health-open-targets'));
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(find.text('יעדי תזונה')))!.settings.name, HealthRoutes.targets);
    await tester.ensureVisible(find.bySemanticsIdentifier('health-open-telegram'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('health-open-telegram'));
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(find.widgetWithText(AppBar, 'Telegram')))!.settings.name, HealthRoutes.telegram);
  });

  testWidgets('a failed load offers retry', (tester) async {
    await tester.pumpWidget(_app(fail: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('אין חיבור לשרת'), findsOneWidget);
  });

  testWidgets('refresh reloads the data', (tester) async {
    _loads = 0;
    await tester.pumpWidget(_app(withData: true));
    await tester.pumpAndSettle();
    final before = _loads;
    await tester.tap(find.byTooltip('רענון'));
    await tester.pumpAndSettle();
    expect(_loads, greaterThan(before));
  });
}

var _loads = 0;

Widget _app({bool withData = false, bool fail = false}) {
  final session = Session.fromJson({
    'access_token': 'test-token',
    'token_type': 'bearer',
    'user': {
      'id': 'test-user',
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'test@example.com',
      'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
    },
  });

  return ProviderScope(
    overrides: [
      currentAuthSessionProvider.overrideWith((ref) => session),
      healthTodayProvider.overrideWith(
        (ref) async => const HealthTodaySummary(
          day: '2026-12-26',
          meals: [],
          calories: 0,
          proteinG: 0,
          carbsG: 0,
          fatG: 0,
          fiberG: 0,
        ),
      ),
      healthOpenDraftsProvider.overrideWith((ref) async => const []),
      healthFoodsProvider.overrideWith((ref) async => withData ? [food('אורז לבן מבושל עם שם ארוך במיוחד')] : const []),
      healthMealsProvider.overrideWith((ref, range) async {
        _loads++;
        if (fail) throw Exception('ClientException: Failed to fetch');
        return withData ? [meal(healthTodayIso(), 500, 30)] : const [];
      }),
      healthTargetsProvider.overrideWith((ref) async => withData ? [target('2020-01-01', 2000, 120)] : const []),
      healthPreferencesProvider.overrideWith((ref) async => const HealthPreferences()),
      healthAiAvailableProvider.overrideWith((ref) async => true),
      healthPackagesProvider.overrideWith((ref) async => const []),
      healthTelegramStatusProvider.overrideWith(
        (ref) async => {'linked': false, 'enabled': false},
      ),
    ],
    child: MaterialApp(
      locale: const Locale('he', 'IL'),
      supportedLocales: const [Locale('he', 'IL')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      onGenerateRoute: HealthRoutes.onGenerateRoute,
      home: const HealthTodayScreen(),
    ),
  );
}
