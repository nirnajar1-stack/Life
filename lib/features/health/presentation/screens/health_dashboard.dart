import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../data/device/health_device.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_analytics.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../../domain/quick_add_ranker.dart';
import '../health_format.dart';
import '../health_routes.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_ui.dart';
import 'health_agent_screen.dart';
import 'health_targets_screen.dart';
import 'health_today_screen.dart';

String _pct(double v, double t) => '${(v / t * 100).round()}%';

class DaySwitcher extends StatelessWidget {
  const DaySwitcher({super.key, required this.title, required this.onPrev, this.onNext, this.onPick});
  final String title;
  final VoidCallback onPrev;
  final VoidCallback? onNext, onPick;
  @override
  Widget build(BuildContext context) => Row(children: [
        IconButton(tooltip: 'אחורה בזמן', onPressed: onPrev, icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: TextButton(
            onPressed: onPick,
            style: TextButton.styleFrom(disabledForegroundColor: AppColors.ink, foregroundColor: AppColors.ink),
            child: Text(title, style: hTitle, textAlign: TextAlign.center),
          ),
        ),
        IconButton(tooltip: 'קדימה בזמן', onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      ]);
}

class HealthDashboard extends ConsumerStatefulWidget {
  const HealthDashboard({super.key, required this.nav});
  final HealthNav nav;
  @override
  ConsumerState<HealthDashboard> createState() => _HealthDashboardState();
}

class _HealthDashboardState extends ConsumerState<HealthDashboard> {
  var _day = healthTodayIso();

  void _go(String d) => setState(() => _day = d);

  @override
  Widget build(BuildContext context) {
    final today = healthTodayIso();
    final isToday = _day == today;
    final prefs = ref.watch(healthPreferencesProvider).valueOrNull ?? const HealthPreferences();
    final hasDrafts = ref.watch(healthOpenDraftsProvider).valueOrNull?.isNotEmpty ?? false;
    final switcher = DaySwitcher(
      title: healthDayTitle(_day),
      onPrev: () => _go(healthShift(_day, -1)),
      onNext: isToday ? null : () => _go(healthShift(_day, 1)),
      onPick: () async {
        final d = await hPickDay(context, _day);
        if (d != null && mounted) _go(d);
      },
    );

    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: switcher),
      ),
      Expanded(
        child: HAsync<List<DayStats>>(
          ref.watch(healthDaysProvider((from: _day, to: _day))),
          onRetry: ref.read(healthActionsProvider).retry,
          builder: (days) {
            final day = days.single;
            final hour = prefs.reminderHour;
            final remind = isToday &&
                hour != null &&
                jerusalemDateTime(DateTime.now()).hour >= hour &&
                day.meals.length < 2;
            if (remind) {
              HealthDevice.notify(today, 'תזכורת תיעוד', 'עוד לא תועדו מספיק ארוחות היום.');
            }
            final summary = _Summary(day, prefs);
            final cta = FilledButton.icon(
              key: const Key('health-log-cta'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: () => widget.nav.log(_day),
              icon: const Icon(Icons.add),
              label: Text(isToday ? 'תיעוד ארוחה' : 'תיעוד ארוחה ל-${healthShortDate(_day)}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            );
            final insight = dailyInsight(day, prefs.priority, isToday: isToday);
            final notes = <Widget>[
              if (hasDrafts) const DraftsCard(),
              if (remind) const HNotice('תזכורת: תועדו פחות משתי ארוחות היום.', icon: Icons.notifications_none, warn: true),
              if (prefs.insightsEnabled) InsightNote(insight.text, insight.question),
            ];
            final meals = HCard(
              title: isToday ? 'ארוחות היום' : 'ארוחות',
              trailing: TextButton(onPressed: () => widget.nav.diary(_day), child: const Text('ליומן')),
              child: day.logged
                  ? MealGroups(day.meals, onAdd: (t) => widget.nav.log(_day, t))
                  : AppEmptyState(
                      compact: true,
                      icon: Icons.restaurant_outlined,
                      title: isToday ? 'עוד לא תועדו ארוחות היום' : 'אין תיעוד ביום הזה',
                    ),
            );
            final quick = _QuickAdd(day: _day, onLibrary: () => widget.nav.open(HealthArea.library));
            return HColumns(
              main: [summary, meals],
              side: [cta, ...notes, quick],
              mobile: [summary, cta, ...notes, meals, quick],
            );
          },
        ),
      ),
    ]);
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.day, this.prefs);
  final DayStats day;
  final HealthPreferences prefs;

  @override
  Widget build(BuildContext context) {
    final hero = prefs.priority.first;
    final rest = prefs.priority.skip(1).toList();
    final value = day.total[hero];
    final target = day.target?.of(hero);
    final over = target != null && !hero.isMinimum && value > target * 1.1;
    const light = TextStyle(color: Color(0xFFD5E3DB), fontSize: 13);
    return HCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: HealthColors.green,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(hero.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: 'בחירת מדדים מועדפים',
                visualDensity: VisualDensity.compact,
                color: Colors.white,
                onPressed: () => hSheet(context, 'מדדים מועדפים', (_) => const PriorityPicker()),
                icon: const Icon(Icons.tune, size: 20),
              ),
            ]),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(day.logged || day.day == healthTodayIso() ? healthNumber(hero, value) : '—',
                  key: const Key('health-hero-value'),
                  style: const TextStyle(color: Colors.white, fontSize: 38, height: 1.1, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(target == null ? healthUnit(hero) : 'מתוך ${healthValue(hero, target)}', style: light)),
              if (target != null && day.logged)
                Text(_pct(value, target),
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 10),
            if (target != null) ...[
              HBar(value / target, color: over ? HealthColors.amber : const Color(0xFFBFE0CC), track: const Color(0xFF3D6457)),
              const SizedBox(height: 8),
              Text(
                !day.logged && day.day != healthTodayIso()
                    ? 'אין נתוני צריכה להשוואה'
                    : value <= target
                        ? 'נותרו ${healthValue(hero, target - value)}'
                        : hero.isMinimum
                            ? 'היעד הושג'
                            : '${healthValue(hero, value - target)} מעל היעד',
                style: light,
              ),
            ] else
              const Text('לא הוגדר יעד', style: light),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: HGap(gap: 12, children: [
            for (final m in rest) _MetricRow(m, day),
            if (prefs.secondary.isNotEmpty)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final m in prefs.secondary) Expanded(child: _Mini(m, day)),
              ]),
            if (day.target == null)
              HNotice(
                day.day == healthTodayIso() ? 'עוד לא הוגדרו יעדים אישיים.' : 'לא היו יעדים בתוקף בתאריך הזה.',
                action: TextButton(
                    onPressed: () => Navigator.of(context).pushNamed(HealthRoutes.targets),
                    child: const Text('הגדרת יעדים')),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow(this.m, this.day);
  final Metric m;
  final DayStats day;
  @override
  Widget build(BuildContext context) {
    final v = day.total[m];
    final t = day.target?.of(m);
    final shown = day.logged || day.day == healthTodayIso();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(m.label, style: hBold),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${shown ? healthNumber(m, v) : '—'} ${t == null ? healthUnit(m) : 'מתוך ${healthValue(m, t)}'}',
            style: hMuted,
            textAlign: TextAlign.end,
          ),
        ),
        if (t != null && shown)
          SizedBox(width: 48, child: Text(_pct(v, t), textAlign: TextAlign.end, style: hBold)),
      ]),
      if (t != null) ...[
        const SizedBox(height: 5),
        HBar(v / t, color: !m.isMinimum && v > t * 1.1 ? HealthColors.over : HealthColors.of(m)),
      ] else if (day.target != null)
        const Text('ללא יעד', style: hMuted),
    ]);
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.m, this.day);
  final Metric m;
  final DayStats day;
  @override
  Widget build(BuildContext context) {
    final v = day.total[m];
    final t = day.target?.of(m);
    final shown = day.logged || day.day == healthTodayIso();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(m.label, style: hMuted),
        Text(shown ? healthValue(m, v) : '—', style: hBold),
        if (t != null) ...[
          const SizedBox(height: 4),
          HBar(v / t, height: 5, color: !m.isMinimum && v > t * 1.1 ? HealthColors.over : HealthColors.of(m)),
          const SizedBox(height: 3),
          Text('${shown ? '${_pct(v, t)} · ' : ''}יעד ${healthNumber(m, t)}', style: const TextStyle(fontSize: 12, color: HealthColors.muted)),
        ] else if (day.target != null)
          const Text('ללא יעד', style: hMuted),
      ]),
    );
  }
}

class _QuickAdd extends ConsumerWidget {
  const _QuickAdd({required this.day, required this.onLibrary});
  final String day;
  final VoidCallback onLibrary;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(healthQuickAddItemsProvider).valueOrNull ?? const <QuickAddItem>[];
    return HCard(
      title: 'בשימוש תכוף',
      trailing: TextButton(onPressed: onLibrary, child: const Text('לספרייה')),
      child: items.isEmpty
          ? const Text('מזונות וארוחות קבועות שתשמרו יופיעו כאן להוספה בלחיצה.', style: hMuted)
          : Column(children: [
              for (final i in items.take(5))
                Row(children: [
                  Icon(i.kind == QuickAddKind.package ? Icons.lunch_dining_outlined : Icons.eco_outlined,
                      size: 18, color: HealthColors.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text('${healthKcalLabel(i.calories)} · חלבון ${healthG(i.proteinG)}', style: hMuted),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'הוספת ${i.name}',
                    color: HealthColors.green,
                    onPressed: () => quickAddWithUndo(context, ref, i, at: healthLogTime(day)),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ]),
            ]),
    );
  }
}
