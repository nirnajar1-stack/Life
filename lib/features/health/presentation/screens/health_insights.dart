import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_analytics.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_ui.dart';
import 'health_agent_screen.dart';
import 'health_today_screen.dart';

String _pct(double r) => '${(r * 100).round()}%';

class HealthInsights extends ConsumerStatefulWidget {
  const HealthInsights({super.key, required this.nav});
  final HealthNav nav;
  @override
  ConsumerState<HealthInsights> createState() => _HealthInsightsState();
}

class _HealthInsightsState extends ConsumerState<HealthInsights> {
  var _len = 7;
  HealthRange? _custom;
  Metric? _metric;
  var _monthly = false;

  Future<void> _pickRange() async {
    final t = healthDate(healthTodayIso());
    final end = DateTime(t.year, t.month, t.day);
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: end,
      initialDateRange: DateTimeRange(start: end.subtract(const Duration(days: 13)), end: end),
      builder: (_, child) => HealthTheme(child: child!),
    );
    if (r == null || !mounted) return;
    final to = healthIso(r.end);
    var from = healthIso(r.start);
    if (healthDaysBetween(from, to) > 365) {
      from = healthShift(to, -365);
      hToast(context, 'הטווח המרבי הוא שנה.');
    }
    setState(() {
      _custom = (from: from, to: to);
      _monthly = healthDaysBetween(from, to) > 45;
    });
  }

  void _meals(String title, List<MealLog> meals) => hSheet(
        context,
        title,
        (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${meals.length} ארוחות', style: hMuted),
          for (final m in meals.reversed.take(60)) MealTile(m, showDate: true),
        ]),
      );

  void _days(String title, List<DayStats> days, Metric m) => hSheet(
        context,
        title,
        (ctx) => days.isEmpty
            ? const Text('אין ימים להצגה.', style: hMuted)
            : Column(children: [
                for (final d in days.reversed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(healthDayTitle(d.day)),
                    subtitle: Text(!d.logged
                        ? 'אין תיעוד'
                        : '${healthValue(m, d.total[m])}${d.target?.of(m) == null ? '' : ' · יעד ${healthValue(m, d.target!.of(m)!)}'}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.nav.diary(d.day);
                    },
                  ),
              ]),
      );

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(healthPreferencesProvider).valueOrNull ?? const HealthPreferences();
    final m = _metric ?? prefs.priority.first;
    final today = healthTodayIso();
    final range = _custom ?? (from: healthShift(today, 1 - _len), to: today);
    final len = healthDaysBetween(range.from, range.to) + 1;
    final full = (from: healthShift(range.from, -len), to: range.to);

    final controls = HGap(gap: 8, children: [
      HChips([
        for (final n in [7, 30, 90])
          HChip('$n ימים',
              selected: _custom == null && _len == n,
              onTap: () => setState(() {
                    _custom = null;
                    _len = n;
                    _monthly = n == 90;
                  })),
        HChip(_custom == null ? 'טווח אחר' : '${healthShortDate(range.from)}–${healthShortDate(range.to)}',
            selected: _custom != null, onTap: _pickRange),
      ]),
      HChips([
        for (final x in Metric.values) HChip(x.label, selected: x == m, onTap: () => setState(() => _metric = x)),
      ]),
    ]);

    return HAsync<List<DayStats>>(
      ref.watch(healthDaysProvider(full)),
      onRetry: ref.read(healthActionsProvider).retry,
      builder: (all) {
        final a = HealthAnalytics(all.sublist(len), previous: all.sublist(0, len));
        if (a.logged.isEmpty) {
          return HColumns(main: [
            controls,
            HCard(
              child: AppEmptyState(
                icon: Icons.insights_outlined,
                title: 'אין נתונים בתקופה הזו',
                message: 'אחרי כמה ימי תיעוד יופיעו כאן מגמות ותובנות.',
                actionLabel: 'תיעוד ארוחה',
                onAction: () => widget.nav.log(today),
              ),
            ),
          ], side: const []);
        }
        final color = HealthColors.of(m);
        final avg = a.average[m];
        final target = a.averageTarget(m);
        final prev = a.previousAverage?[m];
        final total = Nutrients.sum(a.logged.map((d) => d.total));

        final headline = HCard(
          title: 'ממוצע ${m.label} ליום',
          child: HGap(gap: 8, children: [
            Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
              Text(healthValue(m, avg), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: color)),
              Text(target == null ? 'ללא יעד בתקופה' : 'יעד ממוצע ${healthValue(m, target)}', style: hMuted),
            ]),
            Text(
              prev == null || prev == 0
                  ? 'אין נתונים להשוואה מ-$len הימים הקודמים.'
                  : '${avg >= prev ? 'עלייה' : 'ירידה'} של ${_pct(((avg - prev) / prev).abs())} לעומת $len הימים הקודמים (${a.previousLogged} ימי תיעוד)',
              style: hMuted,
            ),
            const Divider(),
            NutrientStrip(a.average),
          ]),
        );

        final trend = HCard(
          title: 'מגמה יומית',
          child: HGap(gap: 8, children: [
            _Trend(a.days, m, onTap: (d) => widget.nav.diary(d.day)),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(healthShortDate(range.from), style: hMuted),
              Text(healthShortDate(range.to), style: hMuted),
            ]),
            const Text('הקו הכהה מסמן את היעד שהיה בתוקף באותו יום. רווח ריק הוא יום ללא תיעוד. לחיצה על עמודה פותחת את היום.', style: hMuted),
          ]),
        );

        final goals = HCard(
          title: 'עמידה ביעדים',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final x in Metric.values)
              Builder(builder: (_) {
                final g = a.goals(x);
                return HBarRow(
                  label: x.label,
                  value: g.rate == null ? 'ללא יעד' : '${_pct(g.rate!)} · ${g.met.length}/${g.eligible} ימים',
                  ratio: g.rate ?? 0,
                  color: HealthColors.of(x),
                  onTap: g.rate == null ? null : () => _days('ימים שבהם הושג יעד ${x.label}', g.met, x),
                );
              }),
            const Text('חלבון וסיבים: לפחות היעד. שאר המדדים: עד 10% מעל או מתחת ליעד.', style: hMuted),
          ]),
        );

        final periods = a.periods(monthly: _monthly).reversed.take(8).toList();
        final peak = periods.fold(1.0, (p, e) => math.max(p, HealthAnalytics.averageOf(e.$2)?[m] ?? 0));
        final compare = HCard(
          title: 'השוואת תקופות',
          child: HGap(gap: 6, children: [
            HChips([
              HChip('שבועות', selected: !_monthly, onTap: () => setState(() => _monthly = false)),
              HChip('חודשים', selected: _monthly, onTap: () => setState(() => _monthly = true)),
            ]),
            for (final p in periods)
              Builder(builder: (_) {
                final v = HealthAnalytics.averageOf(p.$2)?[m];
                final label = _monthly ? DateFormat('MMMM y', 'he').format(healthDate(p.$1)) : 'שבוע ${healthShortDate(p.$1)}';
                return HBarRow(
                  label: label,
                  value: v == null ? 'אין תיעוד' : '${healthValue(m, v)} · ${p.$2.where((d) => d.logged).length} ימים',
                  ratio: (v ?? 0) / peak,
                  color: color,
                  onTap: () => _days(label, p.$2, m),
                );
              }),
          ]),
        );

        Widget shares(String title, List<(String, Bucket)> rows) => HCard(
              title: title,
              child: Column(children: [
                for (final r in rows)
                  HBarRow(
                    label: r.$1,
                    value: total[m] == 0 ? '—' : '${_pct(r.$2.total[m] / total[m])} · ${healthValue(m, r.$2.total[m] / a.logged.length)} ליום',
                    ratio: total[m] == 0 ? 0 : r.$2.total[m] / total[m],
                    color: color,
                    onTap: r.$2.meals.isEmpty ? null : () => _meals(r.$1, r.$2.meals),
                  ),
              ]),
            );
        final types = a.byMealType();
        final hours = a.byHour();

        Widget sources(Metric x) {
          final top = a.topSources(x);
          return HCard(
            title: 'מקורות ${x.label} עיקריים',
            child: top.isEmpty
                ? const Text('אין נתונים.', style: hMuted)
                : Column(children: [
                    for (final f in top)
                      HBarRow(
                        label: f.name,
                        value: '${healthValue(x, f.total[x])}${total[x] > 0 ? ' · ${_pct(f.total[x] / total[x])}' : ''}',
                        ratio: f.total[x] / top.first.total[x],
                        color: HealthColors.of(x),
                        onTap: () => _meals(f.name, f.meals),
                      ),
                  ]),
          );
        }

        final foods = a.commonFoods();
        final common = a.commonMeals();
        Widget ranking(String title, List<(String, int, List<MealLog>)> rows) => HCard(
              title: title,
              child: Column(children: [
                for (final r in rows)
                  HBarRow(label: r.$1, value: '${r.$2} פעמים', ratio: r.$2 / rows.first.$2, onTap: () => _meals(r.$1, r.$3)),
              ]),
            );

        final share = a.estimatedShare;
        final quality = HCard(
          title: 'תיעוד ואמינות',
          child: Column(children: [
            HBarRow(
              label: 'תדירות תיעוד',
              value: '${_pct(a.coverage)} · ${a.logged.length}/${a.days.length} ימים',
              ratio: a.coverage,
              onTap: () => _days('ימים ללא תיעוד', a.days.where((d) => !d.logged).toList(), m),
            ),
            if (share != null) ...[
              HBarRow(
                label: 'רכיבים מאומתים',
                value: '${_pct(1 - share)} · ${a.itemCount - a.estimatedCount}',
                ratio: 1 - share,
                onTap: () => _meals('ארוחות עם ערכים מאומתים', a.meals.where((x) => x.items.any((i) => !i.estimated)).toList()),
              ),
              HBarRow(
                label: 'רכיבים משוערים',
                value: '${_pct(share)} · ${a.estimatedCount}',
                ratio: share,
                color: HealthColors.amber,
                onTap: a.estimatedCount == 0
                    ? null
                    : () => _meals('ארוחות עם ערכים משוערים', a.meals.where((x) => x.hasEstimate).toList()),
              ),
            ],
          ]),
        );

        final note = a.partial
            ? HNotice(
                'הנתונים חלקיים: תועדו ${a.logged.length} מתוך ${a.days.length} ימים. המספרים מתארים רק את מה שתועד ואינם מסקנה על ההרגלים.',
                warn: true)
            : prefs.insightsEnabled
                ? InsightNote(_insight(a), 'אילו הרגלים יש לי?')
                : null;

        return HColumns(
          main: [
            controls,
            if (note != null) note,
            headline,
            trend,
            compare,
            shares('${m.label} לפי סוג ארוחה', [
              for (final t in mealOrder)
                for (final b in types)
                  if (b.label == t) (healthMealTypeLabel(t), b),
            ]),
            shares('${m.label} לפי שעות', [
              for (var i = 0; i < hours.length; i++) ('${hours[i].label} ${healthLtr(hourBuckets[i].$3)}', hours[i]),
            ]),
          ],
          side: [
            goals,
            sources(Metric.protein),
            sources(Metric.fiber),
            ranking('מזונות נפוצים', [for (final f in foods) (f.name, f.count, f.meals)]),
            ranking('ארוחות נפוצות', [for (final b in common) (b.label, b.meals.length, b.meals)]),
            quality,
          ],
        );
      },
    );
  }

  String _insight(HealthAnalytics a) {
    final rated = [
      for (final m in Metric.values)
        if (a.goals(m).eligible >= 3) (m, a.goals(m)),
    ]..sort((x, y) => x.$2.rate!.compareTo(y.$2.rate!));
    if (rated.isEmpty) return 'תיעדתם ב-${a.logged.length} מתוך ${a.days.length} ימים. הגדרת יעדים תוסיף השוואה ליעד.';
    final low = rated.first, high = rated.last;
    return 'יעד ${high.$1.label} הושג ב-${high.$2.met.length} מתוך ${high.$2.eligible} ימים. '
        'יעד ${low.$1.label} הושג ב-${low.$2.met.length} מתוך ${low.$2.eligible}.';
  }
}

class _Trend extends StatelessWidget {
  const _Trend(this.days, this.m, {required this.onTap});
  final List<DayStats> days;
  final Metric m;
  final ValueChanged<DayStats> onTap;

  @override
  Widget build(BuildContext context) {
    final top = days.fold(1.0, (p, d) => math.max(p, math.max(d.total[m], d.target?.of(m) ?? 0))) * 1.08;
    const h = 160.0;
    return SizedBox(
      height: h,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final d in days)
          Expanded(
            child: Tooltip(
              message: '${healthShortDate(d.day)}: ${d.logged ? healthValue(m, d.total[m]) : 'אין תיעוד'}',
              child: InkWell(
                onTap: () => onTap(d),
                child: Stack(alignment: Alignment.bottomCenter, children: [
                  const SizedBox.expand(),
                  FractionallySizedBox(
                    widthFactor: days.length > 40 ? 0.85 : 0.7,
                    child: Container(
                      height: d.logged ? math.max(2, h * d.total[m] / top) : 2,
                      decoration: BoxDecoration(
                        color: d.logged ? HealthColors.of(m) : AppColors.line,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ),
                  ),
                  if (d.target?.of(m) != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: h * d.target!.of(m)! / top,
                      child: Container(height: 2, color: AppColors.ink),
                    ),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
