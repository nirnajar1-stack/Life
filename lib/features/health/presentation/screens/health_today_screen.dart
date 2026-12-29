import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_routes.dart';
import '../widgets/health_auth_gate.dart';
import '../widgets/health_ui.dart';
import 'health_agent_screen.dart';
import 'health_dashboard.dart';
import 'health_diary.dart';
import 'health_insights.dart';
import 'health_library_screen.dart';
import 'health_log.dart';

enum HealthArea {
  today(HealthRoutes.today, 'היום', 'היום', Icons.donut_large_outlined),
  diary(HealthRoutes.diary, 'יומן', 'יומן תזונה', Icons.calendar_month_outlined),
  log(HealthRoutes.log, 'תיעוד', 'תיעוד ארוחה', Icons.add_circle),
  insights(HealthRoutes.insights, 'תובנות', 'תובנות ואנליטיקה', Icons.insights_outlined),
  library(HealthRoutes.library, 'ספרייה', 'ספריית מזונות', Icons.menu_book_outlined);

  const HealthArea(this.route, this.short, this.title, this.icon);
  final String route, short, title;
  final IconData icon;

  static HealthArea forRoute(String? route) =>
      values.firstWhere((a) => a.route == route, orElse: () => today);
}

/// Navigation shared by the five areas.
class HealthNav {
  const HealthNav({required this.open, required this.log, required this.diary});
  final ValueChanged<HealthArea> open;
  final void Function(String day, [String? mealType]) log;
  final ValueChanged<String> diary;
}

class HealthTodayScreen extends StatelessWidget {
  const HealthTodayScreen({super.key, this.initial = HealthArea.today});
  final HealthArea initial;

  @override
  Widget build(BuildContext context) =>
      HealthAuthGate(child: HealthTheme(child: _Shell(initial)));
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell(this.initial);
  final HealthArea initial;
  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> with WidgetsBindingObserver {
  late var _area = widget.initial;
  var _day = healthTodayIso();
  String? _mealType;
  var _diaryDay = healthTodayIso();
  var _visit = 0;

  late final _nav = HealthNav(
    open: (a) => a == HealthArea.log ? _log(healthTodayIso()) : setState(() => _area = a),
    log: _log,
    diary: (d) => setState(() {
      _diaryDay = d;
      _visit++;
      _area = HealthArea.diary;
    }),
  );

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

  /// Picks up meals logged from Telegram while the app was in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(healthActionsProvider).retry();
  }

  void _log(String day, [String? type]) => setState(() {
        _day = day;
        _mealType = type;
        _visit++;
        _area = HealthArea.log;
      });

  void _logged(String day) => setState(() {
        if (day == healthTodayIso()) {
          _area = HealthArea.today;
        } else {
          _diaryDay = day;
          _visit++;
          _area = HealthArea.diary;
        }
      });

  Widget get _body => switch (_area) {
        HealthArea.today => HealthDashboard(nav: _nav),
        HealthArea.diary => HealthDiary(key: ValueKey(_visit), nav: _nav, initialDay: _diaryDay),
        HealthArea.log => HealthLog(key: ValueKey(_visit), day: _day, mealType: _mealType, onSaved: _logged),
        HealthArea.insights => HealthInsights(nav: _nav),
        HealthArea.library => const HealthLibraryScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final content = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      child: SizedBox.expand(key: ValueKey(_area), child: _body),
    );
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(wide ? 'בריאות ותזונה · ${_area.title}' : (_area == HealthArea.today ? 'בריאות' : _area.title),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'רענון',
            onPressed: () => ref.read(healthActionsProvider).retry(),
            icon: const Icon(Icons.refresh),
          ),
          if (!wide) Semantics(
            identifier: 'health-open-agent',
            child: IconButton(
              tooltip: 'עוזר התזונה',
              onPressed: () => openAgent(context),
              icon: const Icon(Icons.chat_bubble_outline),
            ),
          ),
          if (!wide) Semantics(
            identifier: 'health-open-targets',
            child: IconButton(
              tooltip: 'יעדים והגדרות',
              onPressed: () => Navigator.of(context).pushNamed(HealthRoutes.targets),
              icon: const Icon(Icons.tune),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              height: 66,
              backgroundColor: AppColors.card,
              indicatorColor: HealthColors.mint,
              selectedIndex: _area.index,
              onDestinationSelected: (i) => _nav.open(HealthArea.values[i]),
              destinations: [
                for (final a in HealthArea.values)
                  NavigationDestination(
                    key: Key('health-nav-${a.name}'),
                    icon: a == HealthArea.log ? Icon(a.icon, size: 32, color: HealthColors.green) : Icon(a.icon, color: HealthColors.muted),
                    selectedIcon: Icon(a.icon, size: a == HealthArea.log ? 32 : 24, color: HealthColors.green),
                    label: a.short,
                  ),
              ],
            ),
      body: !wide
          ? content
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: 240,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: HGap(gap: 4, children: [
                    for (final a in HealthArea.values)
                      Semantics(
                        identifier: 'health-open-${a.name}',
                        selected: a == _area,
                        child: ListTile(
                          key: Key('health-nav-${a.name}'),
                          selected: a == _area,
                          selectedTileColor: HealthColors.mint,
                          selectedColor: HealthColors.green,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          leading: Icon(a.icon),
                          title: Text(a.title,
                              style: TextStyle(fontWeight: a == _area ? FontWeight.w700 : FontWeight.w500)),
                          onTap: () => _nav.open(a),
                        ),
                      ),
                    const Divider(height: 20),
                    Semantics(identifier: 'health-open-agent', child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: const Text('עוזר התזונה'),
                      onTap: () => openAgent(context),
                    )),
                    Semantics(identifier: 'health-open-targets', child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      leading: const Icon(Icons.tune),
                      title: const Text('יעדים והגדרות'),
                      onTap: () => Navigator.of(context).pushNamed(HealthRoutes.targets),
                    )),
                  ]),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ]),
    );
  }
}
