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
          if (meals.length > 60) const Text('מוצגות 60 האחרונות.', style: hMuted),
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
      HChipRow([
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
            const Divider(height: 8),
            Row(children: [
              for (final x in Metric.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: x == m,
                    child: Material(
                      color: x == m ? HealthColors.of(x).withValues(alpha: 0.12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: Key('health-metric-${x.name}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _metric = x),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          child: Column(children: [
                            FittedBox(
                                child: Text(healthNumber(x, a.average[x]),
                                    style: hNum.copyWith(fontSize: 17, color: HealthColors.of(x)))),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(x.label,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: x == m ? FontWeight.w700 : FontWeight.w400,
                                        color: x == m ? AppColors.ink : HealthColors.muted))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        );

        final weekly = len > 45;
        final trend = HCard(
          title: weekly ? 'מגמה שבועית' : 'מגמה יומית',
          trailing: Text(weekly ? 'ממוצע יומי' : healthUnit(m), style: hMuted),
          child: _Trend(
            key: ValueKey('${range.from}${range.to}'),
            bars: weekly
                ? [
                    for (final p in a.periods(monthly: false))
                      _Bar('שבוע ${healthShortDate(p.$1)}', healthShortDate(p.$1),
                          HealthAnalytics.averageOf(p.$2)?[m], HealthAnalytics(p.$2).averageTarget(m),
                          () => _days('שבוע ${healthShortDate(p.$1)}', p.$2, m)),
                  ]
                : [
                    for (final d in a.days)
                      _Bar(healthDayTitle(d.day), healthShortDate(d.day), d.logged ? d.total[m] : null,
                          d.target?.of(m), () => widget.nav.diary(d.day)),
                  ],
            m: m,
          ),
        );

        final goals = HCard(
          title: 'עמידה ביעדים',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final x in Metric.values)
              Builder(builder: (_) {
                final g = a.goals(x);
                return HBarRow(
                  label: x.label,
                  value: g.rate == null ? 'ללא יעד' : '${_pct(g.rate!)} · ${g.met.length} מתוך ${g.eligible}',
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
              value: '${_pct(a.coverage)} · ${a.logged.length} מתוך ${a.days.length}',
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

        final byType = shares('${m.label} לפי סוג ארוחה', [
          for (final t in mealOrder)
            for (final b in types)
              if (b.label == t) (healthMealTypeLabel(t), b),
        ]);
        final byHour = shares('${m.label} לפי שעות', [
          for (var i = 0; i < hours.length; i++)
            if (hours[i].meals.isNotEmpty) ('${hours[i].label} ${healthLtr(hourBuckets[i].$3)}', hours[i]),
        ]);
        final top = <Widget>[controls, headline, trend, if (note != null) note];
        final side = [
          goals,
          sources(Metric.protein),
          sources(Metric.fiber),
          ranking('מזונות נפוצים', [for (final f in foods) (f.name, f.count, f.meals)]),
          ranking('ארוחות נפוצות', [for (final b in common) (b.label, b.meals.length, b.meals)]),
          quality,
        ];
        return HColumns(
          main: [...top, compare, byType, byHour],
          side: side,
          mobile: [...top, goals, compare, ...side.skip(1).take(2), byType, byHour, ...side.skip(3)],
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

class _Bar {
  const _Bar(this.title, this.label, this.value, this.target, this.open);
  final String title, label;
  final double? value, target;
  final VoidCallback open;
}

/// Bar chart with a value axis, the target in force, and tap-to-inspect.
class _Trend extends StatefulWidget {
  const _Trend({super.key, required this.bars, required this.m});
  final List<_Bar> bars;
  final Metric m;
  @override
  State<_Trend> createState() => _TrendState();
}

class _TrendState extends State<_Trend> {
  int? _sel;

  /// Rounds the axis top up to a friendly number.
  double _nice(double v) {
    if (v <= 0) return 10;
    final mag = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final k in [1.0, 1.2, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0]) {
      if (k * mag >= v) return k * mag;
    }
    return 10 * mag;
  }

  @override
  Widget build(BuildContext context) {
    final bars = widget.bars, m = widget.m;
    final top = _nice(bars.fold(1.0, (p, b) => math.max(p, math.max(b.value ?? 0, b.target ?? 0))) * 1.02);
    const h = 170.0;
    final sel = _sel == null || _sel! >= bars.length ? null : bars[_sel!];
    final step = (bars.length / 6).ceil();
    final axis = hMuted.copyWith(fontSize: 11.5);
    String describe(_Bar b) => b.value == null
        ? 'אין תיעוד'
        : '${healthValue(m, b.value!)}${b.target == null ? '' : ' · יעד ${healthValue(m, b.target!)}'}';
    return HGap(gap: 8, children: [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: sel == null
            ? const Align(alignment: AlignmentDirectional.centerStart, child: Text('הקישו על עמודה לפרטים', style: hMuted))
            : Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(sel.title, style: hBold),
                    Text(describe(sel), style: hMuted),
                  ]),
                ),
                TextButton(onPressed: sel.open, child: const Text('פתיחה')),
              ]),
      ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 40,
          height: h,
          child: Stack(clipBehavior: Clip.none, children: [
            for (final k in [0.0, 0.5, 1.0])
              PositionedDirectional(start: 0, bottom: h * k - 8, child: Text(healthKcal(top * k), style: axis)),
          ]),
        ),
        Expanded(
          child: Column(children: [
            SizedBox(
              height: h,
              child: Stack(children: [
                for (final k in [0.0, 0.5, 1.0])
                  Positioned(left: 0, right: 0, bottom: math.min(h - 1, h * k), child: Container(height: 1, color: AppColors.line)),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var i = 0; i < bars.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: '${bars[i].title}: ${describe(bars[i])}',
                        excludeSemantics: true,
                        onTap: () => setState(() => _sel = i),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _sel = i),
                          child: Stack(alignment: Alignment.bottomCenter, children: [
                            const SizedBox.expand(),
                            if (bars[i].value != null)
                              FractionallySizedBox(
                                widthFactor: bars.length > 20 ? 0.72 : 0.6,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 44),
                                  child: Container(
                                    height: math.max(3, h * bars[i].value! / top),
                                    decoration: BoxDecoration(
                                      color: HealthColors.of(m).withValues(alpha: sel == null || _sel == i ? 1 : 0.35),
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                    ),
                                  ),
                                ),
                              ),
                            if (bars[i].value == null)
                              Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.only(bottom: 3),
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _sel == i ? AppColors.ink : const Color(0xFFB9B2A6)),
                              ),
                            if (bars[i].target != null)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: h * bars[i].target! / top,
                                child: Container(height: 2, color: HealthColors.over),
                              ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
            const SizedBox(height: 6),
            Row(children: [
              for (var i = 0; i < bars.length; i += step)
                Expanded(
                  flex: math.min(step, bars.length - i),
                  child: Text(bars[i].label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      textAlign: step == 1 ? TextAlign.center : TextAlign.start,
                      style: axis),
                ),
            ]),
          ]),
        ),
      ]),
      Wrap(spacing: 14, runSpacing: 4, children: [
        _legend(Container(width: 10, height: 10, color: HealthColors.of(m)), m.label),
        if (bars.any((b) => b.target != null))
          _legend(Container(width: 14, height: 2, color: HealthColors.over), 'היעד שהיה בתוקף'),
        if (bars.any((b) => b.value == null))
          _legend(const Icon(Icons.circle, size: 8, color: Color(0xFFB9B2A6)), 'אין תיעוד'),
      ]),
    ]);
  }

  Widget _legend(Widget mark, String text) =>
      Row(mainAxisSize: MainAxisSize.min, children: [mark, const SizedBox(width: 6), Text(text, style: hMuted)]);
}
