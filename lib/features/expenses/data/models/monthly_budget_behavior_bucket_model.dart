/// Behavioral sub-budget under a category (`monthly_budget_behavior_buckets`).
///
/// Food buckets are a breakdown of the category total — they must NOT be
/// summed again into the monthly expense cap / category budget total.
class MonthlyBudgetBehaviorBucketModel {
  const MonthlyBudgetBehaviorBucketModel({
    required this.id,
    required this.year,
    required this.month,
    required this.category,
    required this.bucketKey,
    required this.bucketName,
    required this.budgetAmount,
    required this.rollover,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final int year;
  final int month;
  final String category;
  final String bucketKey;
  final String bucketName;
  final double budgetAmount;
  final bool rollover;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory MonthlyBudgetBehaviorBucketModel.fromJson(Map<String, dynamic> json) {
    return MonthlyBudgetBehaviorBucketModel(
      id: json['id'] as String,
      year: (json['year'] as num).toInt(),
      month: (json['month'] as num).toInt(),
      category: (json['category'] as String?)?.trim() ?? '',
      bucketKey: (json['bucket_key'] as String?)?.trim() ?? '',
      bucketName: (json['bucket_name'] as String?)?.trim() ?? '',
      budgetAmount: _parseAmount(json['budget_amount']),
      rollover: json['rollover'] as bool? ?? false,
      notes: json['notes'] as String?,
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
