import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../data/device/health_device.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/meal_log_model.dart';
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

    final phone = MediaQuery.sizeOf(context).width < 900;
    final cta = FilledButton.icon(
      key: const Key('health-log-cta'),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
      onPressed: () => widget.nav.log(_day),
      icon: const Icon(Icons.add),
      label: Text(isToday ? 'תיעוד ארוחה' : 'תיעוד ארוחה ל-${healthShortDate(_day)}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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
            final insight = dailyInsight(day, prefs.priority, isToday: isToday);
            final notes = <Widget>[
              if (hasDrafts) const DraftsCard(),
              if (remind) const HNotice('תזכורת: תועדו פחות משתי ארוחות היום.', icon: Icons.notifications_none, warn: true),
              if (prefs.insightsEnabled && day.logged) InsightNote(insight.text, insight.question),
            ];
            final meals = HCard(
              title: isToday ? 'ארוחות היום' : 'ארוחות',
              trailing: TextButton(onPressed: () => widget.nav.diary(_day), child: const Text('ליומן')),
              child: day.logged
                  ? MealGroups(day.meals, showEmpty: false, onAdd: (t) => widget.nav.log(_day, t))
                  : AppEmptyState(
                      compact: true,
                      icon: Icons.restaurant_outlined,
                      title: isToday ? 'עוד לא תועדו ארוחות היום' : 'אין תיעוד ביום הזה',
                      actionLabel: phone && isToday ? 'תיעוד ארוחה' : null,
                      onAction: phone && isToday ? () => widget.nav.log(_day) : null,
                    ),
            );
            final quick = _QuickAdd(day: _day, onLibrary: () => widget.nav.open(HealthArea.library));
            return HColumns(
              main: [summary, meals],
              side: [if (!phone) cta, ...notes, quick],
              mobile: [
                summary,
                if (ref.watch(healthQuickAddItemsProvider).valueOrNull?.isNotEmpty ?? false)
                  _QuickAdd(day: _day, strip: true, onLibrary: () => widget.nav.open(HealthArea.library)),
                ...notes,
                meals,
              ],
            );
          },
        ),
      ),
      // Today the center tab already opens logging within thumb reach.
      if (phone && !isToday)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: SizedBox(width: double.infinity, child: cta),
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
    final isToday = day.day == healthTodayIso();
    const light = TextStyle(color: Color(0xFFD5E3DB), fontSize: 14);
    final status = target == null
        ? 'לא הוגדר יעד'
        : !day.logged
            ? (isToday ? 'היעד להיום: ${healthValue(hero, target)}' : 'אין נתוני צריכה להשוואה')
            : value <= target
                ? 'נותרו ${healthValue(hero, target - value)}'
                : hero.isMinimum
                    ? 'היעד הושג'
                    : '${healthValue(hero, value - target)} מעל היעד';
    return HCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [HealthColors.green, Color(0xFF2F6152)]),
          ),
          padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 8, 16),
          child: Row(children: [
            if (target != null && day.logged) ...[
              SizedBox(
                width: 76,
                height: 76,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: (value / target).clamp(0, 1).toDouble(),
                      strokeWidth: 8,
                      strokeCap: StrokeCap.round,
                      backgroundColor: const Color(0xFF44705F),
                      color: over ? HealthColors.amber : const Color(0xFFC9E8D4),
                    ),
                  ),
                  Text(_pct(value, target),
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                ]),
              ),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hero.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
                  Text(day.logged ? healthNumber(hero, value) : '—',
                      key: const Key('health-hero-value'),
                      style: const TextStyle(color: Colors.white, fontSize: 34, height: 1.15, fontWeight: FontWeight.w700)),
                  if (day.logged || (target != null && !isToday))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(target == null ? healthUnit(hero) : 'מתוך ${healthValue(hero, target)}', style: light),
                    ),
                ]),
                Text(status, style: light),
              ]),
            ),
            IconButton(
              tooltip: 'בחירת מדדים מועדפים',
              color: Colors.white,
              onPressed: () => hSheet(context, 'מדדים מועדפים', (_) => const PriorityPicker()),
              icon: const Icon(Icons.tune, size: 20),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: HGap(gap: 12, children: [
            if (rest.isNotEmpty && (day.logged || day.target != null))
              LayoutBuilder(builder: (_, c) {
                final per = rest.length == 1 ? 1 : (c.maxWidth > 560 ? rest.length.clamp(2, 4) : 2);
                final w = (c.maxWidth - 16 * (per - 1)) / per;
                return Wrap(spacing: 16, runSpacing: 12, children: [
                  for (final m in rest) SizedBox(width: w, child: _MetricRow(m, day)),
                ]);
              }),
            if (prefs.secondary.isNotEmpty && (day.logged || day.target != null))
              Wrap(spacing: 14, runSpacing: 4, children: [
                for (final m in prefs.secondary) _Mini(m, day),
              ]),
            if (day.target == null)
              HNotice(
                isToday ? 'עוד לא הוגדרו יעדים אישיים.' : 'לא היו יעדים בתוקף בתאריך הזה.',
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(m.label, style: hBold)),
        if (t != null && day.logged) Text(_pct(v, t), style: hNum.copyWith(color: HealthColors.of(m))),
      ]),
      Text(
        '${day.logged ? healthNumber(m, v) : '—'} ${t == null ? (day.target == null ? healthUnit(m) : '${healthUnit(m)} · ללא יעד') : 'מתוך ${healthValue(m, t)}'}',
        style: hMuted,
      ),
      if (t != null) ...[
        const SizedBox(height: 6),
        HBar(v / t, height: 7, color: !m.isMinimum && v > t * 1.1 ? HealthColors.over : HealthColors.of(m)),
      ],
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
    final over = t != null && !m.isMinimum && v > t * 1.1;
    return Text.rich(TextSpan(style: hMuted, children: [
      TextSpan(text: '${m.label} '),
      TextSpan(text: day.logged ? healthNumber(m, v) : '—', style: hNum.copyWith(fontSize: 14, color: over ? HealthColors.over : AppColors.ink)),
      TextSpan(text: t == null ? ' ${healthUnit(m)}${day.target == null ? '' : ' · ללא יעד'}' : ' / ${healthValue(m, t)}'),
    ]));
  }
}

class _QuickAdd extends ConsumerWidget {
  const _QuickAdd({required this.day, required this.onLibrary, this.strip = false});
  final String day;
  final VoidCallback onLibrary;
  final bool strip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(healthQuickAddItemsProvider).valueOrNull ?? const <QuickAddItem>[];
    final yesterday = healthShift(day, -1);
    final before = ref.watch(healthMealsProvider((from: yesterday, to: yesterday))).valueOrNull ?? const <MealLog>[];
    final isToday = day == healthTodayIso();
    final now = healthMealTypeAt(DateTime.now());
    // The meal eaten at this time yesterday comes first.
    final repeat = isToday ? before.where((m) => m.mealType == now).lastOrNull : null;
    final entries = <(String, String, IconData, VoidCallback)>[
      if (repeat != null)
        (repeat.name, 'כמו אתמול · ${healthKcalLabel(repeat.totalCalories)}', Icons.replay,
            () => repeatWithUndo(context, ref, repeat)),
      for (final i in items)
        (i.name, '${healthKcalLabel(i.calories)} · חלבון ${healthG(i.proteinG)}',
            i.kind == QuickAddKind.package ? Icons.lunch_dining_outlined : Icons.eco_outlined,
            () => quickAddWithUndo(context, ref, i, at: isToday ? null : healthLogTime(day))),
    ];
    if (strip) {
      if (entries.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('הוספה מהירה', style: hTitle)),
          TextButton(onPressed: onLibrary, child: const Text('לספרייה')),
        ]),
        SizedBox(
          height: 72,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final e = entries[i];
              return SizedBox(
                width: 210,
                child: Semantics(
                  button: true,
                  label: 'הוספת ${e.$1}',
                  child: HCard(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    onTap: e.$4,
                    child: Row(children: [
                      HIcon(e.$3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBold),
                          Text(e.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: hMuted.copyWith(fontSize: 12.5)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ]);
    }
    return HCard(
      title: 'הוספה מהירה',
      trailing: TextButton(onPressed: onLibrary, child: const Text('לספרייה')),
      child: entries.isEmpty
          ? const Text('מזונות וארוחות קבועות שתשמרו יופיעו כאן להוספה בלחיצה.', style: hMuted)
          : HGap(gap: 8, children: [
              for (final e in entries.take(6))
                Row(children: [
                  HIcon(e.$3),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBold),
                      Text(e.$2, style: hMuted),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'הוספת ${e.$1}',
                    color: HealthColors.green,
                    onPressed: e.$4,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ]),
            ]),
    );
  }
}
