import '../../data/models/expense_model.dart';
import '../../data/models/installment_plan_model.dart';
import '../../data/models/monthly_budget_behavior_bucket_model.dart';
import '../../data/models/monthly_budget_model.dart';
import '../../data/models/monthly_budget_summary_model.dart';
import '../../data/models/recurring_expense_model.dart';
import 'expense_amounts.dart';
import 'expense_behavior.dart';
import 'expense_category_taxonomy.dart';
import 'food_behavior_mapping.dart';
import 'variable_pace_forecast.dart' as forecast_lib;

/// Category budget row with actuals, forecast, and optional rollover.
class CategoryBudgetStatus {
  const CategoryBudgetStatus({
    required this.category,
    required this.baseBudget,
    required this.rolloverCredit,
    required this.availableBudget,
    required this.actual,
    required this.forecast,
    required this.rollover,
    this.status = forecast_lib.BudgetStatus.noBudget,
  });

  final String category;
  final double baseBudget;
  final double rolloverCredit;
  final double availableBudget;
  final double actual;
  final double forecast;
  final bool rollover;
  final forecast_lib.BudgetStatus status;

  double get remaining => availableBudget - actual;
  double get utilizationPercent =>
      availableBudget <= 0 ? 0 : (actual / availableBudget) * 100;
  double get forecastVariance => forecast - availableBudget;
}

class FoodBucketStatus {
  const FoodBucketStatus({
    required this.bucketKey,
    required this.bucketName,
    required this.budget,
    required this.actual,
    required this.forecast,
  });

  final String bucketKey;
  final String bucketName;
  final double budget;
  final double actual;
  final double forecast;

  double get remaining => budget - actual;
  double get utilizationPercent =>
      budget <= 0 ? 0 : (actual / budget) * 100;
}

class TemporaryCommitmentStatus {
  const TemporaryCommitmentStatus({
    required this.id,
    required this.title,
    required this.monthlyAmount,
    required this.paidInstallments,
    required this.installmentsTotal,
    required this.remainingInstallments,
    required this.expectedEndDate,
    required this.planTypeLabel,
  });

  final String id;
  final String title;
  final double monthlyAmount;
  final int paidInstallments;
  final int installmentsTotal;
  final int remainingInstallments;
  final DateTime expectedEndDate;
  final String planTypeLabel;
}

/// Full month money picture for the Budget tab.
class MonthlyBudgetOverview {
  const MonthlyBudgetOverview({
    required this.year,
    required this.month,
    required this.hasFramework,
    this.summary,
    required this.incomeTarget,
    required this.actualIncome,
    required this.expectedIncome,
    required this.savingsTarget,
    required this.expenseCap,
    required this.plannedBuffer,
    required this.fixedCommitments,
    required this.recurringVariableForecast,
    required this.temporaryCommitments,
    required this.variableDiscretionaryForecast,
    required this.variableDiscretionaryActual,
    required this.oneTimeActual,
    required this.forecastedTotalExpenses,
    required this.expectedSavings,
    required this.categories,
    required this.foodBuckets,
    required this.temporaryPlans,
    required this.daysElapsed,
    required this.daysInMonth,
    this.homeFoodRatio,
    required this.variablePace,
  });

  final int year;
  final int month;
  final bool hasFramework;
  final MonthlyBudgetSummaryModel? summary;

  final double incomeTarget;
  final double actualIncome;
  final double expectedIncome;
  final double savingsTarget;
  final double expenseCap;
  final double plannedBuffer;

  final double fixedCommitments;
  final double recurringVariableForecast;
  final double temporaryCommitments;
  final double variableDiscretionaryForecast;
  final double variableDiscretionaryActual;
  final double oneTimeActual;

  final double forecastedTotalExpenses;
  final double expectedSavings;

  final List<CategoryBudgetStatus> categories;
  final List<FoodBucketStatus> foodBuckets;
  final List<TemporaryCommitmentStatus> temporaryPlans;

  final int daysElapsed;
  final int daysInMonth;
  final double? homeFoodRatio;
  final forecast_lib.VariablePaceForecast variablePace;

  double get savingsGap => expectedSavings - savingsTarget;

  bool get onSavingsTarget => expectedSavings >= savingsTarget;

  String get savingsMessage {
    final expected = expectedSavings.round();
    final target = savingsTarget.round();
    if (expected >= target) {
      return 'בקצב הנוכחי אתה צפוי לחסוך $expected ₪ — מעל היעד של $target ₪.';
    }
    return 'בקצב הנוכחי אתה צפוי לחסוך $expected ₪ במקום $target ₪.';
  }

  static MonthlyBudgetOverview empty({
    required int year,
    required int month,
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final elapsed = (year == n.year && month == n.month)
        ? forecast_lib.daysElapsedInMonth(n)
        : forecast_lib.daysInMonth(year, month);
    return MonthlyBudgetOverview(
      year: year,
      month: month,
      hasFramework: false,
      incomeTarget: 0,
      actualIncome: 0,
      expectedIncome: 0,
      savingsTarget: 0,
      expenseCap: 0,
      plannedBuffer: 0,
      fixedCommitments: 0,
      recurringVariableForecast: 0,
      temporaryCommitments: 0,
      variableDiscretionaryForecast: 0,
      variableDiscretionaryActual: 0,
      oneTimeActual: 0,
      forecastedTotalExpenses: 0,
      expectedSavings: 0,
      categories: const [],
      foodBuckets: const [],
      temporaryPlans: const [],
      daysElapsed: elapsed,
      daysInMonth: forecast_lib.daysInMonth(year, month),
      variablePace: forecast_lib.VariablePaceForecast.empty(
        year: year,
        month: month,
        daysElapsed: elapsed,
        daysInMonth: forecast_lib.daysInMonth(year, month),
      ),
    );
  }
}

class SixMonthOutlookRow {
  const SixMonthOutlookRow({
    required this.year,
    required this.month,
    required this.incomeTarget,
    required this.savingsTarget,
    required this.expenseCap,
    required this.forecastedExpenses,
    required this.expectedSavings,
    required this.onTrack,
  });

  final int year;
  final int month;
  final double incomeTarget;
  final double savingsTarget;
  final double expenseCap;
  final double forecastedExpenses;
  final double expectedSavings;
  final bool onTrack;
}

class SixMonthSavingsProgress {
  const SixMonthSavingsProgress({
    required this.savingsTargetTotal,
    required this.forecastedSavingsTotal,
    required this.rows,
  });

  final double savingsTargetTotal;
  final double forecastedSavingsTotal;
  final List<SixMonthOutlookRow> rows;

  double get difference => forecastedSavingsTotal - savingsTargetTotal;
}

/// Builds the Budget-tab month overview from already-fetched rows.
MonthlyBudgetOverview buildMonthlyBudgetOverview({
  required int year,
  required int month,
  required MonthlyBudgetSummaryModel? summary,
  required List<MonthlyBudgetModel> budgets,
  required List<MonthlyBudgetBehaviorBucketModel> buckets,
  required List<MonthlyBudgetModel> previousMonthBudgets,
  required List<ExpenseModel> expenses,
  required List<ExpenseModel> previousMonthExpenses,
  required List<RecurringExpenseModel> recurringTemplates,
  required List<InstallmentPlanModel> installmentPlans,
  required double actualIncome,
  DateTime? now,
}) {
  if (summary == null && budgets.isEmpty) {
    return MonthlyBudgetOverview.empty(year: year, month: month, now: now);
  }

  final n = now ?? DateTime.now();
  final isCurrent = year == n.year && month == n.month;
  final elapsed = isCurrent ? forecast_lib.daysElapsedInMonth(n) : forecast_lib.daysInMonth(year, month);
  final inMonth = forecast_lib.daysInMonth(year, month);
  final monthStart = DateTime(year, month);
  final monthEnd = DateTime(year, month + 1);
  final anchor = isCurrent ? n : DateTime(year, month, inMonth);

  final monthExpenses = expenses.where((e) {
    final tx = transactionDate(e);
    return !tx.isBefore(monthStart) && tx.isBefore(monthEnd);
  }).toList();

  final incomeTarget = summary?.incomeTarget ?? 0;
  final savingsTarget = summary?.savingsTarget ?? 0;
  final expenseCap = summary?.expenseCap ?? 0;
  final plannedBuffer = summary?.plannedBuffer ?? 0;
  final expectedIncome = actualIncome > 0 ? actualIncome : incomeTarget;

  // --- Layer A/B from recurring templates (effective / shared) ---
  final activeTemplates =
      recurringTemplates.where((t) => t.isActive).toList(growable: false);

  double fixedCommitments = 0;
  double recurringVariableForecast = 0;
  for (final t in activeTemplates) {
    final behavior = deriveRecurringTemplateBehavior(t);
    final amount = getEffectiveSharedAmount(t.amount ?? 0, t.sharedExp);
    if (behavior == ExpenseBehaviorType.recurringVariable || t.amountVariable) {
      recurringVariableForecast += amount;
    } else {
      fixedCommitments += amount;
    }
  }

  // Prefer summary.recurring_base / temporary when present as planning floor,
  // but live template/plan math drives Expected Savings.
  if (summary != null && fixedCommitments <= 0) {
    fixedCommitments = summary.recurringBase;
  }

  // --- Layer D: temporary commitments (installment plans) ---
  final activePlans =
      installmentPlans.where((p) => p.isActive && !p.isComplete).toList();
  double temporaryCommitments = 0;
  final temporaryPlans = <TemporaryCommitmentStatus>[];
  for (final plan in activePlans) {
    final monthly = plan.actualMonthlyAmount > 0
        ? plan.actualMonthlyAmount
        : getEffectiveSharedAmount(
            plan.installmentsTotal <= 0
                ? 0
                : plan.totalAmount / plan.installmentsTotal,
            plan.sharedExp,
          );
    // Charge due in this calendar month?
    final dueThisMonth = _planChargesInMonth(plan, year, month);
    if (dueThisMonth) {
      temporaryCommitments += monthly;
    }
    final remaining = plan.remainingInstallments;
    final end = DateTime(
      plan.firstChargeDate.year,
      plan.firstChargeDate.month + plan.installmentsTotal - 1,
      plan.firstChargeDate.day.clamp(1, 28),
    );
    temporaryPlans.add(
      TemporaryCommitmentStatus(
        id: plan.id,
        title: plan.title,
        monthlyAmount: monthly,
        paidInstallments: plan.paidInstallments,
        installmentsTotal: plan.installmentsTotal,
        remainingInstallments: remaining,
        expectedEndDate: end,
        planTypeLabel: plan.planType.label,
      ),
    );
  }
  if (summary != null && temporaryCommitments <= 0) {
    temporaryCommitments = summary.temporaryCommitments;
  }

  // --- Actuals by behavior from expenses_new ---
  double variableActual = 0;
  double oneTimeActual = 0;
  double installmentActual = 0;
  final actualByCategory = <String, double>{};
  final foodActualByBucket = <String, double>{};
  final budgetCategoryNames = {for (final b in budgets) b.category};

  for (final e in monthExpenses) {
    final amount = getEffectiveExpenseAmount(e);
    final parent = _budgetCategoryKey(e, budgetCategoryNames);
    actualByCategory[parent] = (actualByCategory[parent] ?? 0) + amount;

    final behavior = deriveExpenseBehavior(e);
    final mid = e.installmentGroupId?.trim();
    if (mid != null && mid.isNotEmpty) {
      installmentActual += amount;
      continue;
    }
    switch (behavior) {
      case ExpenseBehaviorType.variableDiscretionary:
        variableActual += amount;
      case ExpenseBehaviorType.oneTime:
        oneTimeActual += amount;
      case ExpenseBehaviorType.fixedCommitment:
      case ExpenseBehaviorType.recurringVariable:
        break;
    }

    if (parent == foodCategoryName) {
      final key = foodBehaviorBucketKey(e.subCategory);
      if (key != null) {
        foodActualByBucket[key] = (foodActualByBucket[key] ?? 0) + amount;
      }
    }
  }

  // Variable discretionary pace forecast
  final budgetsByCategory = {
    for (final b in budgets) b.category: b.budgetAmount,
  };
  final variablePace = forecast_lib.buildVariablePaceForecast(
    expenses,
    now: anchor,
    budgetsByCategory: budgetsByCategory,
  );
  final variableForecast = variablePace.forecastEom;

  // If we already charged installment rows this month, prefer actual charge
  // total for temporary layer when higher fidelity than plan header.
  if (installmentActual > 0) {
    temporaryCommitments = installmentActual;
  }

  final forecastedTotal = fixedCommitments +
      recurringVariableForecast +
      temporaryCommitments +
      variableForecast +
      oneTimeActual;

  final expectedSavings = expectedIncome - forecastedTotal;

  // Previous month actuals for rollover
  final prevStart = DateTime(year, month - 1);
  final prevEnd = DateTime(year, month);
  final prevBudgetCategoryNames = {
    for (final b in previousMonthBudgets) b.category,
  };
  final prevActualByCategory = <String, double>{};
  for (final e in previousMonthExpenses) {
    final tx = transactionDate(e);
    if (tx.isBefore(prevStart) || !tx.isBefore(prevEnd)) continue;
    final parent = _budgetCategoryKey(e, prevBudgetCategoryNames);
    prevActualByCategory[parent] =
        (prevActualByCategory[parent] ?? 0) + getEffectiveExpenseAmount(e);
  }
  final prevBudgetByCategory = {
    for (final b in previousMonthBudgets) b.category: b.budgetAmount,
  };

  final categoryRows = <CategoryBudgetStatus>[];
  for (final b in budgets) {
    final base = b.budgetAmount;
    var credit = 0.0;
    if (b.rollover) {
      final prevBudget = prevBudgetByCategory[b.category];
      if (prevBudget != null) {
        final prevActual = prevActualByCategory[b.category] ?? 0;
        final unused = prevBudget - prevActual;
        if (unused > 0) credit = unused;
      }
    }
    final available = base + credit;
    final actual = actualByCategory[b.category] ?? 0;
    final matchingPace = variablePace.byCategory
        .where((c) => c.category == b.category)
        .toList();
    final catPace =
        matchingPace.isEmpty ? null : matchingPace.first.forecastEom;
    // For categories that are mostly discretionary, use pace forecast;
    // otherwise fall back to actual.
    final forecast = catPace ?? actual;
    categoryRows.add(
      CategoryBudgetStatus(
        category: b.category,
        baseBudget: base,
        rolloverCredit: credit,
        availableBudget: available,
        actual: actual,
        forecast: forecast,
        rollover: b.rollover,
        status: forecast_lib.resolveBudgetStatus(budget: available, forecast: forecast),
      ),
    );
  }
  categoryRows.sort((a, b) => a.category.compareTo(b.category));

  final foodBuckets = <FoodBucketStatus>[];
  for (final bucket in buckets.where((b) => b.category == foodCategoryName)) {
    final actual = foodActualByBucket[bucket.bucketKey] ?? 0;
    final forecast = elapsed <= 0 ? actual : (actual / elapsed) * inMonth;
    foodBuckets.add(
      FoodBucketStatus(
        bucketKey: bucket.bucketKey,
        bucketName: bucket.bucketName,
        budget: bucket.budgetAmount,
        actual: actual,
        forecast: forecast,
      ),
    );
  }

  final foodActual = actualByCategory[foodCategoryName] ?? 0;
  final homeActual = foodActualByBucket[homeFoodBucketKey] ?? 0;
  final homeRatio = foodActual > 0 ? homeActual / foodActual : null;

  return MonthlyBudgetOverview(
    year: year,
    month: month,
    hasFramework: summary != null,
    summary: summary,
    incomeTarget: incomeTarget,
    actualIncome: actualIncome,
    expectedIncome: expectedIncome,
    savingsTarget: savingsTarget,
    expenseCap: expenseCap,
    plannedBuffer: plannedBuffer,
    fixedCommitments: fixedCommitments,
    recurringVariableForecast: recurringVariableForecast,
    temporaryCommitments: temporaryCommitments,
    variableDiscretionaryForecast: variableForecast,
    variableDiscretionaryActual: variableActual,
    oneTimeActual: oneTimeActual,
    forecastedTotalExpenses: forecastedTotal,
    expectedSavings: expectedSavings,
    categories: categoryRows,
    foodBuckets: foodBuckets,
    temporaryPlans: temporaryPlans,
    daysElapsed: elapsed,
    daysInMonth: inMonth,
    homeFoodRatio: homeRatio,
    variablePace: variablePace,
  );
}

SixMonthSavingsProgress buildSixMonthSavingsProgress({
  required List<MonthlyBudgetSummaryModel> summaries,
  required List<MonthlyBudgetOverview> overviews,
}) {
  final byKey = {
    for (final o in overviews) '${o.year}-${o.month}': o,
  };
  final rows = <SixMonthOutlookRow>[];
  for (final s in summaries) {
    final o = byKey['${s.year}-${s.month}'];
    final forecasted = o?.forecastedTotalExpenses ??
        (s.recurringBase + s.temporaryCommitments + s.variableBudget);
    final expected = o?.expectedSavings ?? (s.incomeTarget - forecasted);
    rows.add(
      SixMonthOutlookRow(
        year: s.year,
        month: s.month,
        incomeTarget: s.incomeTarget,
        savingsTarget: s.savingsTarget,
        expenseCap: s.expenseCap,
        forecastedExpenses: forecasted,
        expectedSavings: expected,
        onTrack: expected >= s.savingsTarget,
      ),
    );
  }
  return SixMonthSavingsProgress(
    savingsTargetTotal:
        rows.fold<double>(0, (sum, r) => sum + r.savingsTarget),
    forecastedSavingsTotal:
        rows.fold<double>(0, (sum, r) => sum + r.expectedSavings),
    rows: rows,
  );
}

/// Prefer exact budget-category labels (closed taxonomy) over analytics parents.
String _budgetCategoryKey(ExpenseModel e, Set<String> budgetCategories) {
  final raw = e.normalizedCategory;
  if (budgetCategories.contains(raw)) return raw;
  final parent = ExpenseCategoryTaxonomy.resolveParent(e.category);
  if (budgetCategories.contains(parent)) return parent;
  return raw.isEmpty ? parent : raw;
}

bool _planChargesInMonth(InstallmentPlanModel plan, int year, int month) {
  final first = DateTime(
    plan.firstChargeDate.year,
    plan.firstChargeDate.month,
  );
  final target = DateTime(year, month);
  if (target.isBefore(first)) return false;
  final monthsSince =
      (target.year - first.year) * 12 + (target.month - first.month);
  if (monthsSince < 0 || monthsSince >= plan.installmentsTotal) return false;
  return true;
}
