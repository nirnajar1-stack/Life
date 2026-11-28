import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/theme/app_theme.dart';
import '../../domain/models/expense_category_taxonomy.dart';
import '../../domain/models/food_behavior_mapping.dart';
import '../../domain/models/monthly_budget_overview.dart';
import '../../domain/models/variable_pace_forecast.dart';
import '../../domain/providers/budget_providers.dart';

final _currency =
    NumberFormat.currency(locale: 'he_IL', symbol: '₪', decimalDigits: 0);

const List<String> _hebrewMonths = [
  '',
  'ינואר',
  'פברואר',
  'מרץ',
  'אפריל',
  'מאי',
  'יוני',
  'יולי',
  'אוגוסט',
  'ספטמבר',
  'אוקטובר',
  'נובמבר',
  'דצמבר',
];

/// Monthly budget framework: savings KPI, layers, categories, 6-month outlook.
class BudgetTab extends ConsumerWidget {
  const BudgetTab({super.key, required this.onRefresh});

  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(budgetMonthProvider);
    final overviewAsync = ref.watch(monthlyBudgetOverviewProvider);
    final sixMonthAsync = ref.watch(sixMonthOutlookProvider);

    return RefreshIndicator(
      onRefresh: () async {
        await refreshBudgets(ref);
        await onRefresh();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          _MonthHeader(month: month),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copyPrevious(context, ref, month),
                icon: const Icon(Icons.copy_all_outlined, size: 18),
                label: const Text('העתק מהחודש הקודם'),
              ),
              OutlinedButton.icon(
                onPressed: () => _addOrEditBudget(context, ref, month),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('הוסף / ערוך תקציב'),
              ),
              if (month.year != 2026 || month.month != 12)
                OutlinedButton.icon(
                  onPressed: () {
                    ref.read(budgetMonthProvider.notifier).state =
                        DateTime(2026, 12);
                  },
                  icon: const Icon(Icons.calendar_month, size: 18),
                  label: const Text('דצמבר 2026'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          overviewAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (e, _) => Text(
              'שגיאה: $e',
              style: const TextStyle(color: AppColors.danger),
            ),
            data: (overview) {
              if (!overview.hasFramework && overview.categories.isEmpty) {
                return _EmptyBudgetState(
                  month: month,
                  onJumpToDecember: () {
                    ref.read(budgetMonthProvider.notifier).state =
                        DateTime(2026, 12);
                  },
                  onCopy: () => _copyPrevious(context, ref, month),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ExpectedSavingsCard(overview: overview),
                  const SizedBox(height: 12),
                  _HeaderKpis(overview: overview),
                  const SizedBox(height: 12),
                  _IncomeCard(overview: overview),
                  const SizedBox(height: 12),
                  _MonthlyOverviewCard(overview: overview),
                  const SizedBox(height: 12),
                  _BufferCard(buffer: overview.plannedBuffer),
                  const SizedBox(height: 16),
                  Text(
                    'תקציב לפי קטגוריה',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  for (final row in overview.categories) ...[
                    _CategoryCard(
                      row: row,
                      foodBuckets: row.category == foodCategoryName
                          ? overview.foodBuckets
                          : const [],
                      homeFoodRatio: row.category == foodCategoryName
                          ? overview.homeFoodRatio
                          : null,
                      daysLeft: overview.daysInMonth - overview.daysElapsed,
                      onEdit: () => _addOrEditBudget(
                        context,
                        ref,
                        month,
                        category: row.category,
                        initialAmount: row.baseBudget,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'שכבות הוצאה',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  _LayersCard(overview: overview),
                  const SizedBox(height: 12),
                  _TemporaryCommitmentsCard(plans: overview.temporaryPlans),
                  const SizedBox(height: 16),
                  Text(
                    'תחזית 6 חודשים',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  sixMonthAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => Text('$e'),
                    data: (progress) => _SixMonthCard(progress: progress),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _copyPrevious(
    BuildContext context,
    WidgetRef ref,
    DateTime month,
  ) async {
    final prev = DateTime(month.year, month.month - 1);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('העתק תקציב'),
        content: Text(
          'להעתיק את התקציב מ־${_hebrewMonths[prev.month]} ${prev.year}?\n'
          'קטגוריות שכבר קיימות בחודש היעד יידלגו (לא יידרסו).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ביטול'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('העתק'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final result = await ref.read(monthlyBudgetRepositoryProvider).copyBudgets(
            sourceYear: prev.year,
            sourceMonth: prev.month,
            targetYear: month.year,
            targetMonth: month.month,
            overwriteExisting: false,
          );
      await refreshBudgets(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('הועתקו ${result.copied} · דולגו ${result.skipped}'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ההעתקה נכשלה: $e')),
      );
    }
  }

  Future<void> _addOrEditBudget(
    BuildContext context,
    WidgetRef ref,
    DateTime month, {
    String? category,
    double? initialAmount,
  }) async {
    final amountCtrl = TextEditingController(
      text: initialAmount != null ? initialAmount.toStringAsFixed(0) : '',
    );
    var selected = category ?? ExpenseCategoryTaxonomy.allParents.first;
    var copyForward = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              title: Text(category == null ? 'תקציב חדש' : 'עדכון תקציב'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selected,
                    decoration: const InputDecoration(labelText: 'קטגוריה'),
                    items: [
                      for (final c in ExpenseCategoryTaxonomy.allParents)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: category != null
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() => selected = v);
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'סכום תקציב',
                      prefixText: '₪ ',
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('העתק גם לחודשים הבאים במסגרת'),
                    value: copyForward,
                    onChanged: (v) => setState(() => copyForward = v ?? false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('ביטול'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('שמור'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved != true) return;
    final amount = double.tryParse(amountCtrl.text.trim());
    if (amount == null || amount < 0) return;

    try {
      final repo = ref.read(monthlyBudgetRepositoryProvider);
      await repo.upsertBudget(
        year: month.year,
        month: month.month,
        category: selected,
        budgetAmount: amount,
      );
      if (copyForward) {
        for (final target in [
          DateTime(2026, 12),
          DateTime(2027, 1),
          DateTime(2027, 2),
          DateTime(2027, 3),
          DateTime(2027, 4),
          DateTime(2027, 5),
        ]) {
          if (!target.isAfter(month)) continue;
          await repo.upsertBudget(
            year: target.year,
            month: target.month,
            category: selected,
            budgetAmount: amount,
          );
        }
      }
      await refreshBudgets(ref);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('שמירה נכשלה: $e')),
      );
    }
  }
}

class _MonthHeader extends ConsumerWidget {
  const _MonthHeader({required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        IconButton(
          tooltip: 'חודש קודם',
          onPressed: () {
            ref.read(budgetMonthProvider.notifier).state =
                DateTime(month.year, month.month - 1);
          },
          icon: const Icon(Icons.chevron_right),
        ),
        Expanded(
          child: Text(
            '${_hebrewMonths[month.month]} ${month.year}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        IconButton(
          tooltip: 'חודש הבא',
          onPressed: () {
            ref.read(budgetMonthProvider.notifier).state =
                DateTime(month.year, month.month + 1);
          },
          icon: const Icon(Icons.chevron_left),
        ),
      ],
    );
  }
}

class _EmptyBudgetState extends StatelessWidget {
  const _EmptyBudgetState({
    required this.month,
    required this.onJumpToDecember,
    required this.onCopy,
  });

  final DateTime month;
  final VoidCallback onJumpToDecember;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.savings_outlined, size: 40, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(
              'אין מסגרת תקציב ל־${_hebrewMonths[month.month]} ${month.year}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'לא ממציאים תקציב. אפשר לעבור לחודש עם מסגרת קיימת או להעתיק מחודש קודם.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onJumpToDecember,
              child: const Text('עבור לדצמבר 2026'),
            ),
            TextButton(
              onPressed: onCopy,
              child: const Text('העתק את התקציב של החודש הקודם'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpectedSavingsCard extends StatelessWidget {
  const _ExpectedSavingsCard({required this.overview});

  final MonthlyBudgetOverview overview;

  @override
  Widget build(BuildContext context) {
    final gap = overview.savingsGap;
    final positive = gap >= 0;
    return Card(
      color: positive
          ? AppColors.income.withValues(alpha: 0.08)
          : AppColors.danger.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'חיסכון צפוי',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 12),
            _kv('יעד', _currency.format(overview.savingsTarget)),
            _kv('צפי', _currency.format(overview.expectedSavings),
                valueColor: positive ? AppColors.income : AppColors.danger),
            _kv(
              'פער',
              '${positive ? '+' : '-'}${_currency.format(gap.abs())}',
              valueColor: positive ? AppColors.income : AppColors.danger,
            ),
            const SizedBox(height: 10),
            Text(
              overview.savingsMessage,
              style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderKpis extends StatelessWidget {
  const _HeaderKpis({required this.overview});

  final MonthlyBudgetOverview overview;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.7,
      children: [
        _KpiTile(label: 'הכנסה מתוכננת', value: overview.incomeTarget),
        _KpiTile(label: 'יעד חיסכון', value: overview.savingsTarget),
        _KpiTile(label: 'תקרת הוצאות', value: overview.expenseCap),
        _KpiTile(
          label: 'חיסכון צפוי',
          value: overview.expectedSavings,
          emphasize: true,
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final double value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            const Spacer(),
            Text(
              _currency.format(value),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: emphasize ? 20 : 18,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IncomeCard extends StatelessWidget {
  const _IncomeCard({required this.overview});

  final MonthlyBudgetOverview overview;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('הכנסה', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            _kv('יעד הכנסה', _currency.format(overview.incomeTarget)),
            _kv(
              'הכנסה בפועל',
              overview.actualIncome > 0
                  ? _currency.format(overview.actualIncome)
                  : 'טרם נרשמה',
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyOverviewCard extends StatelessWidget {
  const _MonthlyOverviewCard({required this.overview});

  final MonthlyBudgetOverview overview;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('סיכום חודשי', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            _kv('הכנסה צפויה', _currency.format(overview.expectedIncome)),
            _kv('התחייבויות קבועות', _currency.format(overview.fixedCommitments)),
            _kv('הוצאות חוזרות',
                _currency.format(overview.recurringVariableForecast)),
            _kv('תשלומים והלוואות',
                _currency.format(overview.temporaryCommitments)),
            _kv('תקציב משתנה (תחזית)',
                _currency.format(overview.variableDiscretionaryForecast)),
            if (overview.oneTimeActual > 0)
              _kv('חד־פעמי בפועל', _currency.format(overview.oneTimeActual)),
            _kv('כרית', _currency.format(overview.plannedBuffer)),
            const Divider(height: 18),
            _kv('סך הוצאות צפוי',
                _currency.format(overview.forecastedTotalExpenses)),
            _kv('יעד חיסכון', _currency.format(overview.savingsTarget)),
            _kv(
              'חיסכון צפוי',
              _currency.format(overview.expectedSavings),
              valueColor: overview.onSavingsTarget
                  ? AppColors.income
                  : AppColors.danger,
            ),
          ],
        ),
      ),
    );
  }
}

class _BufferCard extends StatelessWidget {
  const _BufferCard({required this.buffer});

  final double buffer;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('כרית: ${_currency.format(buffer)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text(
              'רזרבה להוצאות לא צפויות. יתרה שלא נוצלה נשארת כחיסכון.',
              style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.row,
    required this.foodBuckets,
    required this.homeFoodRatio,
    required this.daysLeft,
    required this.onEdit,
  });

  final CategoryBudgetStatus row;
  final List<FoodBucketStatus> foodBuckets;
  final double? homeFoodRatio;
  final int daysLeft;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (row.status) {
      BudgetStatus.onTrack => AppColors.income,
      BudgetStatus.watch => AppColors.warning,
      BudgetStatus.overBudget => AppColors.danger,
      BudgetStatus.noBudget => AppColors.muted,
    };

    return Card(
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      row.category,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      row.status.label,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _kv('תקציב', _currency.format(row.availableBudget)),
              if (row.rolloverCredit > 0)
                _kv(
                  'מתוכו יתרה מועברת',
                  _currency.format(row.rolloverCredit),
                ),
              _kv('הוצא', _currency.format(row.actual)),
              _kv('נשאר', _currency.format(row.remaining)),
              _kv('ניצול', '${row.utilizationPercent.toStringAsFixed(1)}%'),
              _kv('תחזית', _currency.format(row.forecast)),
              _kv(
                row.forecastVariance > 0 ? 'צפי חריגה' : 'צפי יתרה',
                _currency.format(row.forecastVariance.abs()),
                valueColor: row.forecastVariance > 0
                    ? AppColors.danger
                    : AppColors.income,
              ),
              if (foodBuckets.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('פירוט מזון',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final b in foodBuckets) ...[
                  _kv(
                    b.bucketName,
                    '${_currency.format(b.actual)} / ${_currency.format(b.budget)}',
                  ),
                  if (b.bucketKey == 'out_of_home_food' && daysLeft > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'אוכל בחוץ: הוצאת ${_currency.format(b.actual)} מתוך ${_currency.format(b.budget)} ונשארו $daysLeft ימים בחודש.'
                        '${b.forecast > b.budget ? ' בקצב הנוכחי צפוי להגיע ל־${_currency.format(b.forecast)}.' : ''}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                ],
                if (homeFoodRatio != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'אוכל בבית מהווה ${(homeFoodRatio! * 100).toStringAsFixed(0)}% מהוצאות המזון החודש'
                    '${homeFoodRatio! >= homeFoodRatioTarget ? '.' : ' (יעד ≥ 60%).'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LayersCard extends StatelessWidget {
  const _LayersCard({required this.overview});

  final MonthlyBudgetOverview overview;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv('א. התחייבויות קבועות',
                _currency.format(overview.fixedCommitments)),
            _kv('ב. הוצאות חוזרות משתנות',
                _currency.format(overview.recurringVariableForecast)),
            _kv('ג. תקציב משתנה (תחזית)',
                _currency.format(overview.variableDiscretionaryForecast)),
            _kv('ד. התחייבויות זמניות',
                _currency.format(overview.temporaryCommitments)),
            if (overview.oneTimeActual > 0)
              _kv('חד־פעמי בפועל', _currency.format(overview.oneTimeActual)),
          ],
        ),
      ),
    );
  }
}

class _TemporaryCommitmentsCard extends StatelessWidget {
  const _TemporaryCommitmentsCard({required this.plans});

  final List<TemporaryCommitmentStatus> plans;

  @override
  Widget build(BuildContext context) {
    if (plans.isEmpty) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('התחייבויות זמניות',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final p in plans) ...[
              Text(p.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '${_currency.format(p.monthlyAmount)} לחודש · '
                '${p.paidInstallments} מתוך ${p.installmentsTotal} · '
                'נותרו ${p.remainingInstallments} · '
                'סיום ${_hebrewMonths[p.expectedEndDate.month]} ${p.expectedEndDate.year}',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _SixMonthCard extends StatelessWidget {
  const _SixMonthCard({required this.progress});

  final SixMonthSavingsProgress progress;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv('יעד חיסכון מצטבר',
                _currency.format(progress.savingsTargetTotal)),
            _kv('חיסכון צפוי מצטבר',
                _currency.format(progress.forecastedSavingsTotal)),
            _kv(
              'פער',
              '${progress.difference >= 0 ? '+' : '-'}${_currency.format(progress.difference.abs())}',
              valueColor: progress.difference >= 0
                  ? AppColors.income
                  : AppColors.danger,
            ),
            const Divider(height: 20),
            for (final row in progress.rows) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_hebrewMonths[row.month]} ${row.year}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    row.onTrack ? 'על המסלול' : 'מתחת ליעד',
                    style: TextStyle(
                      color: row.onTrack ? AppColors.income : AppColors.danger,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              Text(
                'הכנסה ${_currency.format(row.incomeTarget)} · '
                'תקרה ${_currency.format(row.expenseCap)} · '
                'הוצאות ${_currency.format(row.forecastedExpenses)} · '
                'חיסכון ${_currency.format(row.expectedSavings)}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _kv(String label, String value, {Color? valueColor}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}
