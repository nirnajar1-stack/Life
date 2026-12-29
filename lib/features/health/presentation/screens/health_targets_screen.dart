import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/device/health_device.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/nutrients.dart';
import '../../data/models/nutrition_target_model.dart';
import '../../domain/health_day.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../health_routes.dart';
import '../widgets/health_auth_gate.dart';
import '../widgets/health_ui.dart';

Future<void> _savePrefs(BuildContext context, WidgetRef ref, HealthPreferences p) async {
  try {
    await ref.read(healthActionsProvider).savePreferences(p);
  } catch (e) {
    if (context.mounted) hToast(context, healthError(e));
  }
}

class PriorityPicker extends ConsumerWidget {
  const PriorityPicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(healthPreferencesProvider).valueOrNull ?? const HealthPreferences();
    return HGap(children: [
      const Text('בחרו לפי סדר החשיבות. המדד הראשון יוצג בגדול.', style: hMuted),
      HChips([
        for (final m in Metric.values)
          HChip(
            prefs.priority.contains(m) ? '${prefs.priority.indexOf(m) + 1}. ${m.label}' : m.label,
            selected: prefs.priority.contains(m),
            onTap: () {
              final next = [...prefs.priority];
              if (!next.remove(m)) next.add(m);
              if (next.isEmpty) return hToast(context, 'צריך לבחור לפחות מדד אחד.');
              _savePrefs(context, ref, prefs.copyWith(priority: next));
            },
          ),
      ]),
    ]);
  }
}

class HealthTargetsScreen extends ConsumerStatefulWidget {
  const HealthTargetsScreen({super.key});
  @override
  ConsumerState<HealthTargetsScreen> createState() => _HealthTargetsScreenState();
}

class _HealthTargetsScreenState extends ConsumerState<HealthTargetsScreen> {
  final _fields = {for (final m in Metric.values) m: TextEditingController()};
  final _excluded = TextEditingController();
  var _filled = false;
  var _excludedFilled = false;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [..._fields.values, _excluded]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final v = <Metric, double>{};
    for (final m in Metric.values) {
      final raw = _fields[m]!.text.trim();
      final required = m == Metric.calories || m == Metric.protein;
      final n = raw.isEmpty && !required ? 0.0 : parseNumber(raw);
      if (n == null || (required && n <= 0)) {
        return setState(() => _error = required ? 'יש להזין יעד ${m.label} גדול מאפס.' : 'יעד ${m.label} אינו מספר תקין.');
      }
      v[m] = n;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(healthActionsProvider).saveTarget(
          calories: v[Metric.calories]!,
          proteinG: v[Metric.protein]!,
          fiberG: v[Metric.fiber]!,
          carbsG: v[Metric.carbs]!,
          fatG: v[Metric.fat]!);
      if (mounted) hToast(context, 'היעדים נשמרו ויחולו מהיום');
    } catch (e) {
      if (mounted) setState(() => _error = healthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remind(HealthPreferences p, int? hour) async {
    if (hour != null && p.reminderHour == null && HealthDevice.canNotify) await HealthDevice.askNotify();
    if (mounted) await _savePrefs(context, ref, p.copyWith(reminderHour: () => hour));
  }

  @override
  Widget build(BuildContext context) {
    final targets = ref.watch(healthTargetsProvider);
    final prefs = ref.watch(healthPreferencesProvider).valueOrNull;
    final active = targets.hasValue ? targetOn(targets.requireValue, healthTodayIso()) : null;
    if (!_filled && targets.hasValue) {
      _filled = true;
      for (final m in Metric.values) {
        _fields[m]!.text = fieldText(active?.of(m));
      }
    }
    if (!_excludedFilled && prefs != null) {
      _excludedFilled = true;
      _excluded.text = prefs.excludedFoods.join(', ');
    }
    final goals = HCard(
          title: 'יעדי תזונה',
          child: HAsync<List<NutritionTarget>>(
            targets,
            onRetry: () => ref.invalidate(healthTargetsProvider),
            builder: (list) => HGap(children: [
              const Text('שינוי חל מהיום ואינו משנה את יעדי העבר. קלוריות וחלבון הם חובה; שדה אחר שנשאר ריק פירושו ללא יעד.', style: hMuted),
              HNutrientFields(_fields),
              if (_error != null) Text(_error!, style: const TextStyle(color: HealthColors.over)),
              FilledButton(
                key: const Key('health-target-save'),
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'שומר…' : 'שמירת יעדים'),
              ),
            ]),
          ),
        );
    final history = targets.valueOrNull ?? const <NutritionTarget>[];
    return HealthAuthGate(
      child: Scaffold(
        appBar: AppBar(title: const Text('יעדים והגדרות')),
        body: HColumns(flex: 2, main: [
        goals,
        if (history.isNotEmpty)
          HCard(
            title: 'היסטוריית יעדים',
            child: HGap(children: [
              for (final t in history)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text('מ-${healthShortDate(t.effectiveFrom)}.${t.effectiveFrom.substring(0, 4)}', style: hBold),
                    const SizedBox(width: 8),
                    if (identical(t, active)) const HTag('בתוקף', fg: HealthColors.green, bg: HealthColors.mint),
                  ]),
                  Text([
                    for (final m in Metric.values)
                      if (t.of(m) != null) '${m.label} ${healthValue(m, t.of(m)!)}'
                  ].join(' · '), style: hMuted),
                ]),
            ]),
          ),
        ], side: [
        const HCard(title: 'מדדים מועדפים', child: PriorityPicker()),
        if (prefs != null)
          HCard(
            title: 'תובנות ותזכורות',
            child: HGap(children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('תובנות אישיות'),
                value: prefs.insightsEnabled,
                onChanged: (v) => _savePrefs(context, ref, prefs.copyWith(insightsEnabled: v)),
              ),
              DropdownButtonFormField<int?>(
                initialValue: prefs.reminderHour,
                decoration: const InputDecoration(labelText: 'תזכורת תיעוד'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('כבויה')),
                  for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}:00')),
                ],
                onChanged: (h) => _remind(prefs, h),
              ),
              const Text('התזכורת מופיעה כשפותחים את מסך הבריאות אחרי השעה שנבחרה ותועדו פחות משתי ארוחות.', style: hMuted),
              HField(_excluded, 'מזונות שהעוזר לא יציע', number: false, hint: 'למשל: טונה, בוטנים'),
              OutlinedButton(
                onPressed: () async {
                  final list = _excluded.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).take(30).toList();
                  try {
                    await ref.read(healthActionsProvider).savePreferences(prefs.copyWith(excludedFoods: list));
                    if (context.mounted) hToast(context, 'ההעדפות נשמרו');
                  } catch (e) {
                    if (context.mounted) hToast(context, healthError(e));
                  }
                },
                child: const Text('שמירת העדפות'),
              ),
            ]),
          ),
        Semantics(
          identifier: 'health-open-telegram',
          child: HCard(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ListTile(
              leading: const Icon(Icons.send_outlined, color: HealthColors.green),
              title: const Text('Telegram'),
              subtitle: const Text('תיעוד וסיכומים דרך הבוט'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).pushNamed(HealthRoutes.telegram),
            ),
          ),
        ),
      ]),
      ),
    );
  }
}
