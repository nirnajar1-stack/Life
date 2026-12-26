import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/core/auth/auth_providers.dart';
import 'package:life_app/features/health/data/models/health_today_summary.dart';
import 'package:life_app/features/health/domain/providers/health_providers.dart';
import 'package:life_app/features/health/presentation/health_routes.dart';
import 'package:life_app/features/health/presentation/screens/health_today_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  testWidgets('Health Today יעדים and ספרייה open their own routes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final targets = tester.getRect(find.widgetWithText(TextButton, 'יעדים'));
    final library = tester.getRect(find.widgetWithText(TextButton, 'ספרייה'));
    expect(targets.overlaps(library), isFalse);
    expect(targets.right, lessThanOrEqualTo(library.left));

    await tester.tap(find.bySemanticsIdentifier('health-open-targets'));
    await tester.pumpAndSettle();
    expect(find.text('יעדי תזונה'), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.text('יעדי תזונה')))!.settings.name,
      HealthRoutes.targets,
    );

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('health-open-library'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'ספרייה'), findsOneWidget);
    expect(
      ModalRoute.of(
        tester.element(find.widgetWithText(AppBar, 'ספרייה')),
      )!.settings.name,
      HealthRoutes.library,
    );

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('health-open-telegram'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Telegram'), findsOneWidget);
    expect(
      ModalRoute.of(
        tester.element(find.widgetWithText(AppBar, 'Telegram')),
      )!.settings.name,
      HealthRoutes.telegram,
    );
  });
}

Widget _app() {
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
      healthFoodsProvider.overrideWith((ref) async => const []),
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
