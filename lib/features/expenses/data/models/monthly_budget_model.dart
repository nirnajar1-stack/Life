/// One category budget row for a calendar month (`monthly_budgets`).
class MonthlyBudgetModel {
  const MonthlyBudgetModel({
    required this.id,
    required this.year,
    required this.month,
    required this.category,
    required this.budgetAmount,
    this.subCategory,
    this.budgetScope = 'category_total',
    this.budgetBehavior,
    this.rollover = false,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final int year;
  final int month;
  final String category;
  final double budgetAmount;
  final String? subCategory;
  final String budgetScope;
  final String? budgetBehavior;
  final bool rollover;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory MonthlyBudgetModel.fromJson(Map<String, dynamic> json) {
    return MonthlyBudgetModel(
      id: json['id'] as String,
      year: (json['year'] as num).toInt(),
      month: (json['month'] as num).toInt(),
      category: (json['category'] as String?)?.trim() ?? '',
      budgetAmount: _parseAmount(json['budget_amount']),
      subCategory: (json['sub_category'] as String?)?.trim(),
      budgetScope: (json['budget_scope'] as String?)?.trim().isNotEmpty == true
          ? (json['budget_scope'] as String).trim()
          : 'category_total',
      budgetBehavior: json['budget_behavior'] as String?,
      rollover: json['rollover'] as bool? ?? false,
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJsonForInsert() {
    return {
      'year': year,
      'month': month,
      'category': category,
      'budget_amount': budgetAmount,
      'sub_category': subCategory,
      'budget_scope': budgetScope,
      'budget_behavior': budgetBehavior,
      'rollover': rollover,
      'notes': notes,
    };
  }

  Map<String, dynamic> toJsonForUpdate() {
    return {
      'budget_amount': budgetAmount,
      'rollover': rollover,
      'notes': notes,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  MonthlyBudgetModel copyWith({
    String? id,
    int? year,
    int? month,
    String? category,
    double? budgetAmount,
    String? subCategory,
    String? budgetScope,
    String? budgetBehavior,
    bool? rollover,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MonthlyBudgetModel(
      id: id ?? this.id,
      year: year ?? this.year,
      month: month ?? this.month,
      category: category ?? this.category,
      budgetAmount: budgetAmount ?? this.budgetAmount,
      subCategory: subCategory ?? this.subCategory,
      budgetScope: budgetScope ?? this.budgetScope,
      budgetBehavior: budgetBehavior ?? this.budgetBehavior,
      rollover: rollover ?? this.rollover,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static double _parseAmount(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }
}
