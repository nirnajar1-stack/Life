import 'health_parse.dart';

class MealDraftItem {
  const MealDraftItem({
    required this.id,
    required this.name,
    this.foodItemId,
    required this.quantity,
    required this.servingAmount,
    required this.servingUnit,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fiberG,
    this.matchStage,
    this.confidence,
    required this.resolved,
    this.reason,
    this.candidates = const [],
  });

  final String id;
  final String name;
  final String? foodItemId;
  final double quantity;
  final double servingAmount;
  final String servingUnit;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final String? matchStage;
  final double? confidence;
  final bool resolved;
  final String? reason;
  final List<MealDraftCandidate> candidates;

  factory MealDraftItem.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['candidates'];
    return MealDraftItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      foodItemId: json['food_item_id'] as String?,
      quantity: healthDouble(json['quantity']),
      servingAmount: healthDouble(json['serving_amount']),
      servingUnit: json['serving_unit'] as String? ?? 'unit',
      calories: healthDouble(json['calories']),
      proteinG: healthDouble(json['protein_g']),
      carbsG: healthDouble(json['carbs_g']),
      fatG: healthDouble(json['fat_g']),
      fiberG: healthDouble(json['fiber_g']),
      matchStage: json['match_stage'] as String?,
      confidence:
          json['confidence'] == null ? null : healthDouble(json['confidence']),
      resolved: json['resolved'] as bool? ?? json['food_item_id'] != null,
      reason: json['reason'] as String?,
      candidates: rawCandidates is List
          ? rawCandidates
              .map((item) => MealDraftCandidate.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList()
          : const [],
    );
  }

  MealDraftItem copyWith({
    String? name,
    String? foodItemId,
    double? quantity,
    double? servingAmount,
    String? servingUnit,
    bool clearFood = false,
  }) {
    return MealDraftItem(
      id: id,
      name: name ?? this.name,
      foodItemId: clearFood ? null : (foodItemId ?? this.foodItemId),
      quantity: quantity ?? this.quantity,
      servingAmount: servingAmount ?? this.servingAmount,
      servingUnit: servingUnit ?? this.servingUnit,
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      fiberG: fiberG,
      matchStage: matchStage,
      confidence: confidence,
      resolved: clearFood ? false : (foodItemId ?? this.foodItemId) != null,
      reason: reason,
      candidates: candidates,
    );
  }

  Map<String, dynamic> toUpdateJson() {
    return {
      'text': name,
      'name': name,
      'food_item_id': foodItemId,
      'quantity': quantity,
      'serving_amount': servingAmount,
      'serving_unit': servingUnit,
    };
  }
}

class MealDraftCandidate {
  const MealDraftCandidate({required this.id, required this.name});

  final String id;
  final String name;

  factory MealDraftCandidate.fromJson(Map<String, dynamic> json) {
    return MealDraftCandidate(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
    );
  }
}

class MealDraft {
  const MealDraft({
    required this.id,
    required this.status,
    required this.name,
    this.mealType,
    this.mealTypeSource,
    required this.eatenAt,
    this.rawText,
    required this.requiresConfirmation,
    required this.canCommit,
    this.blockReason,
    this.matchedPackageId,
    this.items = const [],
  });

  final String id;
  final String status;
  final String name;
  final String? mealType;
  final String? mealTypeSource;
  final DateTime eatenAt;
  final String? rawText;
  final bool requiresConfirmation;
  final bool canCommit;
  final String? blockReason;
  final String? matchedPackageId;
  final List<MealDraftItem> items;

  factory MealDraft.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return MealDraft(
      id: json['id'] as String,
      status: json['status'] as String? ?? 'open',
      name: json['name'] as String? ?? '',
      mealType: json['meal_type'] as String?,
      mealTypeSource: json['meal_type_source'] as String?,
      eatenAt: DateTime.parse(json['eaten_at'] as String),
      rawText: json['raw_text'] as String?,
      requiresConfirmation: json['requires_confirmation'] as bool? ?? true,
      canCommit: json['can_commit'] as bool? ?? false,
      blockReason: json['block_reason'] as String?,
      matchedPackageId: json['matched_package_id'] as String?,
      items: rawItems is List
          ? rawItems
              .map((item) => MealDraftItem.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList()
          : const [],
    );
  }
}

class PackageSuggestion {
  const PackageSuggestion({
    required this.patternKey,
    required this.occurrenceCount,
    required this.prompt,
  });

  final String patternKey;
  final int occurrenceCount;
  final String prompt;

  factory PackageSuggestion.fromJson(Map<String, dynamic> json) {
    return PackageSuggestion(
      patternKey: json['pattern_key'] as String,
      occurrenceCount: healthInt(json['occurrence_count']),
      prompt: json['prompt'] as String? ?? 'save_as_package',
    );
  }
}

class MealCommitResult {
  const MealCommitResult({
    required this.idempotentReplay,
    required this.mealLogId,
    required this.draftId,
    this.packageSuggestion,
  });

  final bool idempotentReplay;
  final String mealLogId;
  final String draftId;
  final PackageSuggestion? packageSuggestion;

  factory MealCommitResult.fromJson(Map<String, dynamic> json) {
    final meal = Map<String, dynamic>.from(json['meal_log'] as Map);
    final suggestion = json['package_suggestion'];
    return MealCommitResult(
      idempotentReplay: json['idempotent_replay'] as bool? ?? false,
      mealLogId: meal['id'] as String,
      draftId: json['draft_id'] as String,
      packageSuggestion: suggestion is Map
          ? PackageSuggestion.fromJson(Map<String, dynamic>.from(suggestion))
          : null,
    );
  }
}
