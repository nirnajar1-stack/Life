import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/features/expenses/data/models/expense_model.dart';
import 'package:life_app/features/expenses/data/models/installment_plan_model.dart';
import 'package:life_app/features/expenses/data/models/monthly_budget_behavior_bucket_model.dart';
import 'package:life_app/features/expenses/data/models/monthly_budget_model.dart';
import 'package:life_app/features/expenses/data/models/monthly_budget_summary_model.dart';
import 'package:life_app/features/expenses/data/models/recurring_expense_model.dart';
import 'package:life_app/features/expenses/domain/models/expense_amounts.dart';
import 'package:life_app/features/expenses/domain/models/expense_behavior.dart';
import 'package:life_app/features/expenses/domain/models/food_behavior_mapping.dart';
import 'package:life_app/features/expenses/domain/models/monthly_budget_overview.dart';
import 'package:life_app/features/expenses/domain/models/variable_pace_forecast.dart';

MonthlyBudgetSummaryModel _decSummary() {
  final now = DateTime(2026, 12, 1);
  return MonthlyBudgetSummaryModel(
    id: 's1',
    year: 2026,
    month: 12,
    incomeTarget: 21000,
    savingsTarget: 8000,
    expenseCap: 13000,
    recurringBase: 4678.01,
    temporaryCommitments: 1617.37,
    variableBudget: 5600,
    plannedBuffer: 1104.62,
    createdAt: now,
    updatedAt: now,
  );
}

List<MonthlyBudgetModel> _decBudgets() {
  final now = DateTime(2026, 12, 1);
  const amounts = <String, double>{
    'מזון': 2000,
    'תחבורה': 700,
    'בריאות': 700,
    'בילויים ופנאי': 500,
    'מתנות ותרומות': 300,
    'טיפוח': 200,
    'עישון': 200,
    'ביגוד והנעלה': 250,
    'קניות': 250,
    'הוצאות אישיות': 100,
    'שונות': 100,
    'נסיעות ונופש': 300,
  };
  const rollover = {'ביגוד והנעלה', 'קניות', 'נסיעות ונופש'};
  return [
    for (final e in amounts.entries)
      MonthlyBudgetModel(
        id: e.key,
        year: 2026,
        month: 12,
        category: e.key,
        budgetAmount: e.value,
        rollover: rollover.contains(e.key),
        createdAt: now,
        updatedAt: now,
      ),
  ];
}

List<MonthlyBudgetBehaviorBucketModel> _decBuckets() {
  final now = DateTime(2026, 12, 1);
  return [
    MonthlyBudgetBehaviorBucketModel(
      id: '1',
      year: 2026,
      month: 12,
      category: 'מזון',
      bucketKey: 'home_food',
      bucketName: 'אוכל בבית',
      budgetAmount: 1250,
      rollover: false,
      createdAt: now,
      updatedAt: now,
    ),
    MonthlyBudgetBehaviorBucketModel(
      id: '2',
      year: 2026,
      month: 12,
      category: 'מזון',
      bucketKey: 'out_of_home_food',
      bucketName: 'אוכל בחוץ',
      budgetAmount: 600,
      rollover: false,
      createdAt: now,
      updatedAt: now,
    ),
    MonthlyBudgetBehaviorBucketModel(
      id: '3',
      year: 2026,
      month: 12,
      category: 'מזון',
      bucketKey: 'snacks_drinks',
      bucketName: 'נשנושים ושתייה',
      budgetAmount: 150,
      rollover: false,
      createdAt: now,
      updatedAt: now,
    ),
  ];
}

ExpenseModel _expense({
  required int id,
  required String name,
  required double amount,
  required DateTime date,
  String category = 'מזון',
  String sub = 'סופר',
  int sharedExp = 0,
  String? installmentGroupId,
  String? behavior,
  int? isFixed,
}) {
  return ExpenseModel(
    id: id,
    createdAt: date,
    itemName: name,
    amount: amount,
    category: category,
    subCategory: sub,
    sharedExp: sharedExp,
    installmentGroupId: installmentGroupId,
    expenseBehaviorType: behavior,
    isFixed: isFixed,
    source: 'test',
    uuid: 'u-$id',
    insertedAt: date,
    purchaseDate: DateTime(date.year, date.month, date.day),
    paidAmount: amount,
  );
}

void main() {
  test('Dec 2026 framework numbers', () {
    final overview = buildMonthlyBudgetOverview(
      year: 2026,
      month: 12,
      summary: _decSummary(),
      budgets: _decBudgets(),
      buckets: _decBuckets(),
      previousMonthBudgets: const [],
      expenses: const [],
      previousMonthExpenses: const [],
      recurringTemplates: [
        RecurringExpenseModel(
          id: 'r1',
          title: 'ועד בית',
          amount: 300,
          category: 'דיור',
          subCategory: 'ועד בית',
          dayOfMonth: 1,
          sharedExp: 2,
          startDate: DateTime(2026, 1, 1),
          createdAt: DateTime(2026, 1, 1),
        ),
        RecurringExpenseModel(
          id: 'r2',
          title: 'חשמל',
          amount: 223,
          category: 'דיור',
          subCategory: 'חשמל',
          dayOfMonth: 28,
          sharedExp: 2,
          amountVariable: true,
          startDate: DateTime(2026, 1, 1),
          createdAt: DateTime(2026, 1, 1),
        ),
      ],
      installmentPlans: const [],
      actualIncome: 0,
      now: DateTime(2026, 12, 15),
    );

    expect(overview.incomeTarget, 21000);
    expect(overview.savingsTarget, 8000);
    expect(overview.expenseCap, 13000);
    expect(overview.expectedIncome, 21000);

    final food = overview.categories.firstWhere((c) => c.category == 'מזון');
    expect(food.baseBudget, 2000);
    expect(overview.foodBuckets.map((b) => b.budget).toList(), [1250, 600, 150]);
    // Buckets must not inflate category budget.
    expect(
      overview.foodBuckets.fold<double>(0, (s, b) => s + b.budget),
      2000,
    );

    // Shared: ועד בית 300 / 2 = 150
    expect(overview.fixedCommitments, 150);
    // חשמל baseline 223 / 2
    expect(overview.recurringVariableForecast, 111.5);
  });

  test('shared helper + installments excluded from daily pace', () {
    expect(getEffectiveSharedAmount(300, 2), 150);
    final installment = _expense(
      id: 1,
      name: 'הלוואה לקניית הרכב',
      amount: 1324,
      date: DateTime(2026, 12, 10),
      category: 'תחבורה',
      sub: 'הלוואת רכב',
      installmentGroupId: 'plan',
    );
    expect(deriveExpenseBehavior(installment).countsInDailyPace, isFalse);

    final pace = buildVariablePaceForecast(
      [
        installment,
        _expense(
          id: 2,
          name: 'קפה',
          amount: 20,
          date: DateTime(2026, 12, 10),
          sub: 'בתי קפה',
        ),
      ],
      now: DateTime(2026, 12, 10),
    );
    expect(pace.variableSpendMtd, 20);
  });

  test('food mapping + home food ratio', () {
    expect(foodBehaviorBucketKey('סופר'), 'home_food');
    expect(foodBehaviorBucketKey('מסעדות'), 'out_of_home_food');
    expect(foodBehaviorBucketKey('חטיפים'), 'snacks_drinks');

    final overview = buildMonthlyBudgetOverview(
      year: 2026,
      month: 12,
      summary: _decSummary(),
      budgets: _decBudgets(),
      buckets: _decBuckets(),
      previousMonthBudgets: const [],
      expenses: [
        _expense(
          id: 1,
          name: 'סופר',
          amount: 680,
          date: DateTime(2026, 12, 5),
          sub: 'סופר',
        ),
        _expense(
          id: 2,
          name: 'מסעדה',
          amount: 320,
          date: DateTime(2026, 12, 6),
          sub: 'מסעדות',
        ),
      ],
      previousMonthExpenses: const [],
      recurringTemplates: const [],
      installmentPlans: const [],
      actualIncome: 21000,
      now: DateTime(2026, 12, 15),
    );

    expect(overview.homeFoodRatio, closeTo(680 / 1000, 0.001));
    final home =
        overview.foodBuckets.firstWhere((b) => b.bucketKey == 'home_food');
    expect(home.actual, 680);
    expect(home.budget, 1250);
  });

  test('rollover is dynamic and does not mutate history', () {
    final prevBudgets = [
      MonthlyBudgetModel(
        id: 'c',
        year: 2026,
        month: 11,
        category: 'ביגוד והנעלה',
        budgetAmount: 250,
        rollover: true,
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 1),
      ),
    ];
    final overview = buildMonthlyBudgetOverview(
      year: 2026,
      month: 12,
      summary: _decSummary(),
      budgets: _decBudgets(),
      buckets: _decBuckets(),
      previousMonthBudgets: prevBudgets,
      expenses: const [],
      previousMonthExpenses: [
        _expense(
          id: 9,
          name: 'חולצה',
          amount: 50,
          date: DateTime(2026, 11, 10),
          category: 'ביגוד והנעלה',
          sub: 'ביגוד',
        ),
      ],
      recurringTemplates: const [],
      installmentPlans: const [],
      actualIncome: 0,
      now: DateTime(2026, 12, 15),
    );

    final clothing =
        overview.categories.firstWhere((c) => c.category == 'ביגוד והנעלה');
    expect(clothing.baseBudget, 250);
    expect(clothing.rolloverCredit, 200);
    expect(clothing.availableBudget, 450);
    // Historical budget row unchanged conceptually (still 250 in input).
    expect(prevBudgets.first.budgetAmount, 250);
  });

  test('one_time counts in expected savings but not daily pace', () {
    final overview = buildMonthlyBudgetOverview(
      year: 2026,
      month: 12,
      summary: _decSummary(),
      budgets: _decBudgets(),
      buckets: _decBuckets(),
      previousMonthBudgets: const [],
      expenses: [
        _expense(
          id: 1,
          name: 'טיסה',
          amount: 2000,
          date: DateTime(2026, 12, 3),
          category: 'נסיעות ונופש',
          sub: 'טיסות',
          behavior: 'one_time',
        ),
      ],
      previousMonthExpenses: const [],
      recurringTemplates: const [],
      installmentPlans: [
        InstallmentPlanModel(
          id: 'p1',
          title: 'הלוואת רכב',
          totalAmount: 63546,
          installmentsTotal: 48,
          planType: InstallmentPlanType.loan,
          category: 'תחבורה',
          subCategory: 'הלוואת רכב',
          firstChargeDate: DateTime(2026, 3, 10),
          purchaseDate: DateTime(2026, 3, 10),
          createdAt: DateTime(2026, 3, 1),
          paidInstallments: 9,
          monthlyAmount: 1324,
          remainingAmount: 1324 * 39,
        ),
      ],
      actualIncome: 21000,
      now: DateTime(2026, 12, 15),
    );

    expect(overview.oneTimeActual, 2000);
    expect(overview.temporaryCommitments, 1324);
    expect(overview.variableDiscretionaryActual, 0);
    expect(overview.forecastedTotalExpenses, greaterThan(2000));
    expect(
      overview.expectedSavings,
      overview.expectedIncome - overview.forecastedTotalExpenses,
    );
  });
}
