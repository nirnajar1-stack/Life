import 'health_parse.dart';
import 'meal_draft_model.dart';
import 'nutrients.dart';

class HealthPreferences {
  const HealthPreferences({
    this.priority = const [Metric.calories, Metric.protein, Metric.fiber],
    this.excludedFoods = const [],
    this.insightsEnabled = true,
    this.reminderHour,
  });

  final List<Metric> priority;
  final List<String> excludedFoods;
  final bool insightsEnabled;
  final int? reminderHour;

  List<Metric> get secondary =>
      Metric.values.where((m) => !priority.contains(m)).toList();

  factory HealthPreferences.fromJson(Map<String, dynamic> json) =>
      HealthPreferences(
        priority: [
          for (final name in json['priority_metrics'] as List)
            ...Metric.values.where((m) => m.name == name),
        ],
        excludedFoods: [for (final f in json['excluded_foods'] as List) '$f'],
        insightsEnabled: json['insights_enabled'] as bool? ?? true,
        reminderHour:
            json['reminder_hour'] == null ? null : healthInt(json['reminder_hour']),
      );

  Map<String, dynamic> toJson() => {
        'priority_metrics': [for (final m in priority) m.name],
        'excluded_foods': excludedFoods,
        'insights_enabled': insightsEnabled,
        'reminder_hour': reminderHour,
      };

  HealthPreferences copyWith({
    List<Metric>? priority,
    List<String>? excludedFoods,
    bool? insightsEnabled,
    int? Function()? reminderHour,
  }) =>
      HealthPreferences(
        priority: priority ?? this.priority,
        excludedFoods: excludedFoods ?? this.excludedFoods,
        insightsEnabled: insightsEnabled ?? this.insightsEnabled,
        reminderHour: reminderHour == null ? this.reminderHour : reminderHour(),
      );
}

/// A product read from a barcode or a nutrition label. Values may be missing.
class ScannedProduct {
  const ScannedProduct({
    required this.name,
    this.brand,
    this.barcode,
    this.imageUrl,
    required this.servingAmount,
    required this.servingUnit,
    this.defaultAmount,
    required this.values,
    required this.origin,
    this.foodItemId,
  });

  final String name;
  final String? brand, barcode, imageUrl, foodItemId;
  final double servingAmount;
  final String servingUnit;
  final double? defaultAmount;
  final Map<Metric, double?> values;
  final String origin;

  factory ScannedProduct.fromJson(Map<String, dynamic> json) => ScannedProduct(
        name: json['name'] as String,
        brand: json['brand'] as String?,
        barcode: json['barcode'] as String?,
        imageUrl: json['image_url'] as String?,
        servingAmount: healthDouble(json['serving_amount']),
        servingUnit: json['serving_unit'] as String,
        defaultAmount: healthNullableDouble(json['default_amount']),
        values: {for (final m in Metric.values) m: healthNullableDouble(json[m.column])},
        origin: json['origin'] as String,
        foodItemId: json['food_item_id'] as String?,
      );
}

class AgentReply {
  const AgentReply(this.text, {this.draft, this.intent});
  final String text;
  final MealDraft? draft;
  final Map<String, dynamic>? intent;

  factory AgentReply.fromJson(Map<String, dynamic> json) => AgentReply(
        json['reply'] as String? ?? '',
        draft: json['draft'] is Map
            ? MealDraft.fromJson(Map<String, dynamic>.from(json['draft'] as Map))
            : null,
        intent: json['intent'] is Map
            ? Map<String, dynamic>.from(json['intent'] as Map)
            : null,
      );
}
