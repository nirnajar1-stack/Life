import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/supabase/supabase_providers.dart';
import '../../../income/data/models/income_model.dart';
import '../../../income/domain/providers/income_providers.dart'
    show incomesRawProvider;
import '../../data/models/monthly_budget_behavior_bucket_model.dart';
import '../../data/models/monthly_budget_model.dart';
import '../../data/models/monthly_budget_summary_model.dart';
import '../../data/repositories/monthly_budget_repository.dart';
import '../models/monthly_budget_overview.dart';
import '../models/variable_pace_forecast.dart';
import 'expense_providers.dart';
import 'installment_plan_providers.dart';
import 'recurring_expense_providers.dart';

final monthlyBudgetRepositoryProvider =
    Provider<MonthlyBudgetRepository>((ref) {
  return MonthlyBudgetRepository(ref.watch(supabaseClientProvider));
});

/// Selected budget month (defaults to current calendar month).
final budgetMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month);
});

final monthlyBudgetsProvider =
    FutureProvider<List<MonthlyBudgetModel>>((ref) async {
  final month = ref.watch(budgetMonthProvider);
  return ref.watch(monthlyBudgetRepositoryProvider).getBudgetsForMonth(
        year: month.year,
        month: month.month,
      );
});

final monthlyBudgetSummaryProvider =
    FutureProvider<MonthlyBudgetSummaryModel?>((ref) async {
  final month = ref.watch(budgetMonthProvider);
  return ref.watch(monthlyBudgetRepositoryProvider).getSummaryForMonth(
        year: month.year,
        month: month.month,
      );
});

final monthlyBudgetBucketsProvider =
    FutureProvider<List<MonthlyBudgetBehaviorBucketModel>>((ref) async {
  final month = ref.watch(budgetMonthProvider);
  return ref
      .watch(monthlyBudgetRepositoryProvider)
      .getBehaviorBucketsForMonth(year: month.year, month: month.month);
});

final previousMonthBudgetsProvider =
    FutureProvider<List<MonthlyBudgetModel>>((ref) async {
  final month = ref.watch(budgetMonthProvider);
  final prev = DateTime(month.year, month.month - 1);
  return ref.watch(monthlyBudgetRepositoryProvider).getBudgetsForMonth(
        year: prev.year,
        month: prev.month,
      );
});

/// Seeded planning window Dec 2026 → May 2027.
final budgetFrameworkSummariesProvider =
    FutureProvider<List<MonthlyBudgetSummaryModel>>((ref) async {
  return ref.watch(monthlyBudgetRepositoryProvider).getSummariesInRange(
        from: DateTime(2026, 12),
        toInclusive: DateTime(2027, 5),
      );
});

Map<String, double> _budgetMap(List<MonthlyBudgetModel> rows) => {
      for (final row in rows) row.category: row.budgetAmount,
    };

double _incomeForMonth(List<IncomeModel> incomes, DateTime month) {
  final start = DateTime(month.year, month.month);
  final end = DateTime(month.year, month.month + 1);
  return incomes
      .where(
        (i) => !i.createdAt.isBefore(start) && i.createdAt.isBefore(end),
      )
      .fold<double>(0, (s, i) => s + i.amount);
}

/// Variable pace forecast for the selected budget/analysis month.
final variablePaceForecastProvider =
    Provider<AsyncValue<VariablePaceForecast>>((ref) {
  final month = ref.watch(budgetMonthProvider);
  final budgetsAsync = ref.watch(monthlyBudgetsProvider);
  final expensesAsync = ref.watch(expensesRawProvider);

  return expensesAsync.when(
    loading: () => const AsyncValue.loading(),
    error: (e, st) => AsyncValue.error(e, st),
    data: (expenses) {
      return budgetsAsync.when(
        loading: () => const AsyncValue.loading(),
        error: (e, st) => AsyncValue.error(e, st),
        data: (budgets) {
          final now = DateTime.now();
          final anchor = (month.year == now.year && month.month == now.month)
              ? now
              : DateTime(
                  month.year,
                  month.month,
                  daysInMonth(month.year, month.month),
                );
          return AsyncValue.data(
            buildVariablePaceForecast(
              expenses,
              now: anchor,
              budgetsByCategory: _budgetMap(budgets),
            ),
          );
        },
      );
    },
  );
});

final dailyVariableTrendProvider =
    Provider<AsyncValue<List<({DateTime date, double total})>>>((ref) {
  final month = ref.watch(budgetMonthProvider);
  return ref.watch(expensesRawProvider).whenData((expenses) {
    final now = DateTime.now();
    final anchor = (month.year == now.year && month.month == now.month)
        ? now
        : DateTime(
            month.year,
            month.month,
            daysInMonth(month.year, month.month),
          );
    return buildDailyVariableTrend(expenses, now: anchor);
  });
});

final monthlyBalanceProvider = Provider<AsyncValue<MonthlyBalance>>((ref) {
  final month = ref.watch(budgetMonthProvider);
  final expensesAsync = ref.watch(expensesRawProvider);
  final incomesRaw = ref.watch(incomesRawProvider);

  return expensesAsync.when(
    loading: () => const AsyncValue.loading(),
    error: (e, st) => AsyncValue.error(e, st),
    data: (expenses) {
      return incomesRaw.when(
        loading: () => const AsyncValue.loading(),
        error: (e, st) => AsyncValue.error(e, st),
        data: (incomes) {
          final incomeTotal = _incomeForMonth(incomes, month);
          final now = DateTime.now();
          final anchor = (month.year == now.year && month.month == now.month)
              ? now
              : DateTime(
                  month.year,
                  month.month,
                  daysInMonth(month.year, month.month),
                );
          return AsyncValue.data(
            MonthlyBalance.fromExpenses(
              expenses: expenses,
              totalIncome: incomeTotal,
              now: anchor,
            ),
          );
        },
      );
    },
  );
});

/// Composed monthly budget overview for the Budget tab.
final monthlyBudgetOverviewProvider =
    Provider<AsyncValue<MonthlyBudgetOverview>>((ref) {
  final month = ref.watch(budgetMonthProvider);
  final summaryAsync = ref.watch(monthlyBudgetSummaryProvider);
  final budgetsAsync = ref.watch(monthlyBudgetsProvider);
  final bucketsAsync = ref.watch(monthlyBudgetBucketsProvider);
  final prevBudgetsAsync = ref.watch(previousMonthBudgetsProvider);
  final expensesAsync = ref.watch(expensesRawProvider);
  final incomesAsync = ref.watch(incomesRawProvider);
  final recurringAsync = ref.watch(recurringExpensesProvider);
  final plansAsync = ref.watch(installmentPlansProvider);

  if (summaryAsync.isLoading ||
      budgetsAsync.isLoading ||
      bucketsAsync.isLoading ||
      prevBudgetsAsync.isLoading ||
      expensesAsync.isLoading ||
      incomesAsync.isLoading ||
      recurringAsync.isLoading ||
      plansAsync.isLoading) {
    return const AsyncValue.loading();
  }

  Object? error;
  StackTrace? st;
  for (final async in [
    summaryAsync,
    budgetsAsync,
    bucketsAsync,
    prevBudgetsAsync,
    expensesAsync,
    incomesAsync,
    recurringAsync,
    plansAsync,
  ]) {
    if (async.hasError) {
      error = async.error;
      st = async.stackTrace;
      break;
    }
  }
  if (error != null) return AsyncValue.error(error, st ?? StackTrace.current);

  final prev = DateTime(month.year, month.month - 1);
  final prevStart = DateTime(prev.year, prev.month);
  final prevEnd = DateTime(month.year, month.month);
  final expenses = expensesAsync.value!;
  final prevExpenses = expenses.where((e) {
    final tx = e.transactionDate;
    return !tx.isBefore(prevStart) && tx.isBefore(prevEnd);
  }).toList();

  final overview = buildMonthlyBudgetOverview(
    year: month.year,
    month: month.month,
    summary: summaryAsync.value,
    budgets: budgetsAsync.value!,
    buckets: bucketsAsync.value!,
    previousMonthBudgets: prevBudgetsAsync.value!,
    expenses: expenses,
    previousMonthExpenses: prevExpenses,
    recurringTemplates: recurringAsync.value!,
    installmentPlans: plansAsync.value!,
    actualIncome: _incomeForMonth(incomesAsync.value!, month),
  );
  return AsyncValue.data(overview);
});

/// Async 6-month outlook with per-month category/framework data.
final sixMonthOutlookProvider =
    FutureProvider<SixMonthSavingsProgress>((ref) async {
  final summaries = await ref.watch(budgetFrameworkSummariesProvider.future);
  final expenses = await ref.watch(expensesRawProvider.future);
  final incomes = await ref.watch(incomesRawProvider.future);
  final recurring = await ref.watch(recurringExpensesProvider.future);
  final plans = await ref.watch(installmentPlansProvider.future);
  final repo = ref.watch(monthlyBudgetRepositoryProvider);

  final overviews = <MonthlyBudgetOverview>[];
  for (final s in summaries) {
    final budgets =
        await repo.getBudgetsForMonth(year: s.year, month: s.month);
    final buckets =
        await repo.getBehaviorBucketsForMonth(year: s.year, month: s.month);
    final prev = DateTime(s.year, s.month - 1);
    final prevBudgets =
        await repo.getBudgetsForMonth(year: prev.year, month: prev.month);
    final prevStart = DateTime(prev.year, prev.month);
    final monthStart = DateTime(s.year, s.month);
    final prevExpenses = expenses.where((e) {
      final tx = e.transactionDate;
      return !tx.isBefore(prevStart) && tx.isBefore(monthStart);
    }).toList();

    overviews.add(
      buildMonthlyBudgetOverview(
        year: s.year,
        month: s.month,
        summary: s,
        budgets: budgets,
        buckets: buckets,
        previousMonthBudgets: prevBudgets,
        expenses: expenses,
        previousMonthExpenses: prevExpenses,
        recurringTemplates: recurring,
        installmentPlans: plans,
        actualIncome: _incomeForMonth(incomes, monthStart),
        now: DateTime(s.year, s.month, daysInMonth(s.year, s.month)),
      ),
    );
  }

  return buildSixMonthSavingsProgress(
    summaries: summaries,
    overviews: overviews,
  );
});

Future<void> refreshBudgets(WidgetRef ref) async {
  ref.invalidate(monthlyBudgetsProvider);
  ref.invalidate(monthlyBudgetSummaryProvider);
  ref.invalidate(monthlyBudgetBucketsProvider);
  ref.invalidate(previousMonthBudgetsProvider);
  ref.invalidate(budgetFrameworkSummariesProvider);
  ref.invalidate(sixMonthOutlookProvider);
}
