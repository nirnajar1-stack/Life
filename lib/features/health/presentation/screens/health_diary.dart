import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_analytics.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_ui.dart';
import 'health_dashboard.dart';
import 'health_today_screen.dart';

enum _View { day, week, month }

const _weekdays = ['א׳', 'ב׳', 'ג׳', 'ד׳', 'ה׳', 'ו׳', 'ש׳'];

class HealthDiary extends ConsumerStatefulWidget {
  const HealthDiary({super.key, required this.nav, required this.initialDay});
  final HealthNav nav;
  final String initialDay;
  @override
  ConsumerState<HealthDiary> createState() => _HealthDiaryState();
}

class _HealthDiaryState extends ConsumerState<HealthDiary> {
  late var _day = widget.initialDay;
  var _view = _View.day;
  var _searching = false;
  var _query = '';
  String? _type;
  String? _food;

  String get _today => healthTodayIso();

  HealthRange get _range {
    if (_searching) return (from: healthShift(_today, -179), to: _today);
    if (_view == _View.week) {
      final s = healthWeekStart(_day);
      return (from: s, to: healthShift(s, 6));
    }
    final d = healthDate(_day);
    return (from: healthIso(DateTime.utc(d.year, d.month)), to: healthIso(DateTime.utc(d.year, d.month + 1, 0)));
  }

  void _move(int dir) {
    final d = healthDate(_day);
    final next = switch (_view) {
      _View.day => healthShift(_day, dir),
      _View.week => healthShift(_day, 7 * dir),
      _View.month => healthIso(DateTime.utc(d.year, d.month + dir)),
    };
    setState(() => _day = next.compareTo(_today) > 0 ? _today : next);
  }

  void _open(String d) => setState(() {
        _day = d;
        _view = _View.day;
      });

  @override
  Widget build(BuildContext context) {
    final range = _range;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Row(children: [
            Expanded(
              child: _searching
                  ? TextField(
                      key: const Key('health-diary-search'),
                      autofocus: true,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: const InputDecoration(hintText: 'חיפוש ארוחה או מזון', prefixIcon: Icon(Icons.search)),
                    )
                  : SegmentedButton<_View>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: _View.day, label: Text('יום')),
                        ButtonSegment(value: _View.week, label: Text('שבוע')),
                        ButtonSegment(value: _View.month, label: Text('חודש')),
                      ],
                      selected: {_view},
                      onSelectionChanged: (s) => setState(() => _view = s.first),
                    ),
            ),
            IconButton(
              tooltip: _searching ? 'סגירת חיפוש' : 'חיפוש וסינון',
              onPressed: () => setState(() {
                _searching = !_searching;
                _query = '';
                _type = null;
                _food = null;
              }),
              icon: Icon(_searching ? Icons.close : Icons.search),
            ),
          ]),
        ),
      ),
      Expanded(
        child: HAsync<List<DayStats>>(
          ref.watch(healthDaysProvider(range)),
          onRetry: ref.read(healthActionsProvider).retry,
          builder: _searching ? _search : _browse,
        ),
      ),
    ]);
  }

  Widget _browse(List<DayStats> days) {
    final range = _range;
    final selected = days.firstWhere((d) => d.day == _day);
    final title = switch (_view) {
      _View.day => healthDayTitle(_day),
      _View.week => '${healthShortDate(range.from)} – ${healthShortDate(range.to)}',
      _View.month => DateFormat('MMMM y', 'he').format(healthDate(_day)),
    };
    final canNext = _view == _View.day ? _day != _today : range.to.compareTo(_today) < 0;
    final switcher = DaySwitcher(
      title: title,
      onPrev: () => _move(-1),
      onNext: canNext ? () => _move(1) : null,
      onPick: () async {
        final d = await hPickDay(context, _day);
        if (d != null && mounted) setState(() => _day = d);
      },
    );
    final past = days.where((d) => d.day.compareTo(_today) <= 0).toList();
    final detail = _detail(selected);
    switch (_view) {
      case _View.day:
        final cal = HCard(title: DateFormat('MMMM y', 'he').format(healthDate(_day)), child: _calendar(days));
        return HColumns(main: [switcher, detail], side: [cal]);
      case _View.week:
        return HColumns(main: [
          switcher,
          HCard(
            child: Column(children: [
              for (final d in past) _dayRow(d),
            ]),
          ),
        ], side: [_period(past)]);
      case _View.month:
        return HColumns(
          main: [HCard(child: Column(children: [switcher, _calendar(days)])), _period(past)],
          side: [detail],
        );
    }
  }

  Widget _period(List<DayStats> days) {
    final a = HealthAnalytics(days);
    return HCard(
      title: 'ממוצע יומי',
      trailing: Text('${a.logged.length} מתוך ${days.length} ימים תועדו', style: hMuted),
      child: a.logged.isEmpty
          ? const Text('אין תיעוד בתקופה הזו.', style: hMuted)
          : HGap(gap: 8, children: [
              NutrientStrip(a.average),
              const Text('הממוצע מחושב רק על ימים עם תיעוד.', style: hMuted),
            ]),
    );
  }

  Widget _detail(DayStats d) => HCard(
        key: const Key('health-diary-day'),
        title: _view == _View.day ? 'סיכום היום' : healthDayTitle(d.day),
        trailing: TextButton.icon(
            onPressed: () => widget.nav.log(d.day), icon: const Icon(Icons.add, size: 18), label: const Text('הוספה')),
        child: !d.logged
            ? const AppEmptyState(
                compact: true,
                icon: Icons.event_busy_outlined,
                title: 'אין תיעוד ביום הזה',
                message: 'אפשר להוסיף ארוחה בדיעבד.')
            : HGap(children: [
                NutrientStrip(d.total),
                Text(
                  d.target == null
                      ? 'לא היו יעדים בתוקף בתאריך הזה.'
                      : 'יעד: ${[
                          for (final m in [Metric.calories, Metric.protein, Metric.fiber])
                            if (d.target!.of(m) != null) '${m.label} ${healthValue(m, d.target!.of(m)!)}'
                        ].join(' · ')}',
                  style: hMuted,
                ),
                MealGroups(d.meals, onAdd: (t) => widget.nav.log(d.day, t)),
              ]),
      );

  Widget _dayRow(DayStats d) {
    final t = d.target?.of(Metric.calories);
    return InkWell(
      onTap: () => _open(d.day),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(healthDayTitle(d.day), style: hBold)),
            Text(d.logged ? healthKcalLabel(d.total.calories) : 'אין תיעוד', style: d.logged ? hBold : hMuted),
          ]),
          if (d.logged) ...[
            if (t != null) ...[const SizedBox(height: 6), HBar(d.total.calories / t, height: 6)],
            const SizedBox(height: 4),
            Text('${d.meals.length} ארוחות · ${healthMacros(d.total)}', style: hMuted),
          ],
        ]),
      ),
    );
  }

  Widget _calendar(List<DayStats> days) {
    final lead = healthDate(days.first.day).weekday % 7;
    return Column(children: [
      Row(children: [for (final w in _weekdays) Expanded(child: Center(child: Text(w, style: hMuted)))]),
      const SizedBox(height: 4),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.05,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        children: [
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (final d in days) _cell(d),
        ],
      ),
      const SizedBox(height: 8),
      const HChips([
        HTag('יש תיעוד', fg: HealthColors.green, bg: HealthColors.mint),
        HTag('● יעד הקלוריות הושג', fg: HealthColors.green, bg: Colors.transparent),
        HTag('ללא רקע: אין תיעוד', bg: Colors.transparent),
      ]),
    ]);
  }

  Widget _cell(DayStats d) {
    final future = d.day.compareTo(_today) > 0;
    final sel = d.day == _day;
    final t = d.target?.of(Metric.calories);
    final met = d.logged && t != null && Metric.calories.met(d.total.calories, t);
    final fg = sel ? Colors.white : future ? AppColors.line : d.logged ? HealthColors.green : HealthColors.muted;
    return Semantics(
      button: !future,
      selected: sel,
      label: '${healthDayTitle(d.day)}, ${d.logged ? healthKcalLabel(d.total.calories) : 'אין תיעוד'}',
      excludeSemantics: true,
      onTap: future ? null : () => setState(() => _day = d.day),
      child: Material(
        color: sel ? HealthColors.green : d.logged ? HealthColors.mint : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: future ? null : () => setState(() => _day = d.day),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${healthDate(d.day).day}',
                  style: TextStyle(color: fg, fontWeight: d.logged ? FontWeight.w700 : FontWeight.w400)),
              if (d.logged) Text(healthKcal(d.total.calories), style: TextStyle(fontSize: 10, color: fg)),
              if (met) Icon(Icons.circle, size: 6, color: fg),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _search(List<DayStats> days) {
    final all = [for (final d in days.reversed) ...d.meals.reversed];
    final foods = <String, String>{for (final m in all) for (final i in m.items) i.foodKey: i.name};
    final names = foods.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final List<MealLog> found = filterMeals(all, query: _query, mealType: _type, foodKey: _food);
    final filters = HCard(
      title: 'סינון',
      child: HGap(children: [
        HChips([
          HChip('הכול', selected: _type == null, onTap: () => setState(() => _type = null)),
          for (final t in mealOrder)
            HChip(healthMealTypeLabel(t), selected: _type == t, onTap: () => setState(() => _type = t)),
        ]),
        DropdownButtonFormField<String?>(
          initialValue: foods.containsKey(_food) ? _food : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'מזון'),
          items: [
            const DropdownMenuItem(value: null, child: Text('כל המזונות')),
            for (final e in names) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _food = v),
        ),
      ]),
    );
    final results = HCard(
      title: '${found.length} ארוחות',
      trailing: const Text('180 הימים האחרונים', style: hMuted),
      child: found.isEmpty
          ? const AppEmptyState(compact: true, icon: Icons.search_off, title: 'לא נמצאו ארוחות')
          : Column(children: [
              for (final m in found.take(100)) MealTile(m, showDate: true),
              if (found.length > 100) const Text('מוצגות 100 האחרונות. צמצמו את החיפוש.', style: hMuted),
            ]),
    );
    return HColumns(main: [results], side: [filters], mobile: [filters, results]);
  }
}
