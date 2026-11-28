/// Month-level budget framework row (`monthly_budget_summary`).
class MonthlyBudgetSummaryModel {
  const MonthlyBudgetSummaryModel({
    required this.id,
    required this.year,
    required this.month,
    required this.incomeTarget,
    required this.savingsTarget,
    required this.expenseCap,
    required this.recurringBase,
    required this.temporaryCommitments,
    required this.variableBudget,
    required this.plannedBuffer,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final int year;
  final int month;
  final double incomeTarget;
  final double savingsTarget;
  final double expenseCap;
  final double recurringBase;
  final double temporaryCommitments;
  final double variableBudget;
  final double plannedBuffer;
  final DateTime createdAt;
  final DateTime updatedAt;

  DateTime get monthStart => DateTime(year, month);

  factory MonthlyBudgetSummaryModel.fromJson(Map<String, dynamic> json) {
    return MonthlyBudgetSummaryModel(
      id: json['id'] as String,
      year: (json['year'] as num).toInt(),
      month: (json['month'] as num).toInt(),
      incomeTarget: _parseAmount(json['income_target']),
      savingsTarget: _parseAmount(json['savings_target']),
      expenseCap: _parseAmount(json['expense_cap']),
      recurringBase: _parseAmount(json['recurring_base']),
      temporaryCommitments: _parseAmount(json['temporary_commitments']),
      variableBudget: _parseAmount(json['variable_budget']),
      plannedBuffer: _parseAmount(json['planned_buffer']),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  static double _parseAmount(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }
}
