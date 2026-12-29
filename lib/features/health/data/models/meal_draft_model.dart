import 'health_parse.dart';

class MealDraftItem {
  const MealDraftItem({
    required this.id,
    required this.name,
    this.foodItemId,
    this.brand,
    required this.quantity,
    required this.servingAmount,
    required this.servingUnit,
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fiberG,
    this.matchStage,
    this.confidence,
    required this.resolved,
    this.reason,
    this.candidates = const [],
    this.nutritionSource,
    this.estimated = false,
    this.assumptions = const [],
    this.estimatedWeightG,
    this.needsReview = false,
    this.baseServingAmount,
    this.baseServingUnit,
    this.baseCalories,
    this.baseProteinG,
    this.baseCarbsG,
    this.baseFatG,
    this.baseFiberG,
    this.saveToLibrary = false,
    this.manualEdit = false,
    this.valuesVerified = false,
  });

  final String id;
  final String name;
  final String? foodItemId;
  final String? brand;
  final double quantity;
  final double servingAmount;
  final String servingUnit;
  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final double? fiberG;
  final String? matchStage;
  final double? confidence;
  final bool resolved;
  final String? reason;
  final List<MealDraftCandidate> candidates;
  final String? nutritionSource;
  final bool estimated;
  final List<String> assumptions;
  final double? estimatedWeightG;
  final bool needsReview;
  final double? baseServingAmount;
  final String? baseServingUnit;
  final double? baseCalories;
  final double? baseProteinG;
  final double? baseCarbsG;
  final double? baseFatG;
  final double? baseFiberG;
  final bool saveToLibrary;
  final bool manualEdit;
  final bool valuesVerified;

  bool get nutrientsComplete =>
      calories != null &&
      proteinG != null &&
      carbsG != null &&
      fatG != null &&
      fiberG != null;

  factory MealDraftItem.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['candidates'];
    final rawAssumptions = json['assumptions'];
    return MealDraftItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      foodItemId: json['food_item_id'] as String?,
      brand: json['brand'] as String?,
      quantity: healthDouble(json['quantity']),
      servingAmount: healthDouble(json['serving_amount']),
      servingUnit: json['serving_unit'] as String? ?? 'unit',
      calories: healthNullableDouble(json['calories']),
      proteinG: healthNullableDouble(json['protein_g']),
      carbsG: healthNullableDouble(json['carbs_g']),
      fatG: healthNullableDouble(json['fat_g']),
      fiberG: healthNullableDouble(json['fiber_g']),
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
      nutritionSource: json['nutrition_source'] as String?,
      estimated: json['estimated'] as bool? ?? false,
      assumptions: rawAssumptions is List
          ? rawAssumptions.map((item) => item.toString()).toList()
          : const [],
      estimatedWeightG: healthNullableDouble(json['estimated_weight_g']),
      needsReview: json['needs_review'] as bool? ?? false,
      baseServingAmount: healthNullableDouble(json['base_serving_amount']),
      baseServingUnit: json['base_serving_unit'] as String?,
      baseCalories: healthNullableDouble(json['base_calories']),
      baseProteinG: healthNullableDouble(json['base_protein_g']),
      baseCarbsG: healthNullableDouble(json['base_carbs_g']),
      baseFatG: healthNullableDouble(json['base_fat_g']),
      baseFiberG: healthNullableDouble(json['base_fiber_g']),
      saveToLibrary: json['save_to_library'] as bool? ?? false,
      valuesVerified: json['values_verified'] as bool? ?? false,
    );
  }

  MealDraftItem copyWith({
    String? name,
    String? foodItemId,
    double? quantity,
    double? servingAmount,
    String? servingUnit,
    double? calories,
    double? proteinG,
    double? carbsG,
    double? fatG,
    double? fiberG,
    bool? saveToLibrary,
    bool? manualEdit,
    bool? valuesVerified,
    bool replaceNutrients = false,
    bool clearFood = false,
  }) {
    return MealDraftItem(
      id: id,
      name: name ?? this.name,
      foodItemId: clearFood ? null : (foodItemId ?? this.foodItemId),
      brand: brand,
      quantity: quantity ?? this.quantity,
      servingAmount: servingAmount ?? this.servingAmount,
      servingUnit: servingUnit ?? this.servingUnit,
      calories: replaceNutrients ? calories : (calories ?? this.calories),
      proteinG: replaceNutrients ? proteinG : (proteinG ?? this.proteinG),
      carbsG: replaceNutrients ? carbsG : (carbsG ?? this.carbsG),
      fatG: replaceNutrients ? fatG : (fatG ?? this.fatG),
      fiberG: replaceNutrients ? fiberG : (fiberG ?? this.fiberG),
      matchStage: matchStage,
      confidence: confidence,
      resolved: clearFood ? false : (resolved || foodItemId != null),
      reason: reason,
      candidates: candidates,
      nutritionSource: manualEdit == true ? 'manual' : nutritionSource,
      estimated: valuesVerified == true
          ? false
          : (valuesVerified == false && this.valuesVerified
              ? true
              : (manualEdit == true ? true : estimated)),
      assumptions: assumptions,
      estimatedWeightG: estimatedWeightG,
      needsReview: needsReview,
      baseServingAmount: baseServingAmount,
      baseServingUnit: baseServingUnit,
      baseCalories: baseCalories,
      baseProteinG: baseProteinG,
      baseCarbsG: baseCarbsG,
      baseFatG: baseFatG,
      baseFiberG: baseFiberG,
      saveToLibrary: saveToLibrary ?? this.saveToLibrary,
      manualEdit: manualEdit ?? this.manualEdit,
      valuesVerified: valuesVerified ?? this.valuesVerified,
    );
  }

  Map<String, dynamic> toUpdateJson() {
    return {
      'id': id,
      'text': name,
      'match_stage': matchStage,
      'confidence': confidence,
      'name': name,
      'brand': brand,
      'food_item_id': foodItemId,
      'quantity': quantity,
      'serving_amount': servingAmount,
      'serving_unit': servingUnit,
      'nutrition_source': nutritionSource,
      'estimated': estimated,
      'assumptions': assumptions,
      'estimated_weight_g': estimatedWeightG,
      'needs_review': needsReview,
      'base_serving_amount': baseServingAmount,
      'base_serving_unit': baseServingUnit,
      'base_calories': baseCalories,
      'base_protein_g': baseProteinG,
      'base_carbs_g': baseCarbsG,
      'base_fat_g': baseFatG,
      'base_fiber_g': baseFiberG,
      'save_to_library': saveToLibrary,
      'manual_edit': manualEdit,
      'values_verified': valuesVerified,
      if (manualEdit) ...{
        'calories': calories,
        'protein_g': proteinG,
        'carbs_g': carbsG,
        'fat_g': fatG,
        'fiber_g': fiberG,
      },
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
    this.source = 'manual',
    this.replacesMealLogId,
  });

  final String source;
  final String? replacesMealLogId;
  bool get isEdit => replacesMealLogId != null;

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
      source: json['source'] as String? ?? 'manual',
      replacesMealLogId: json['replaces_meal_log_id'] as String?,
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

class FoodMatchConflict {
  const FoodMatchConflict({
    required this.draftItemId,
    required this.foodItemId,
    required this.name,
    required this.calories,
    required this.servingAmount,
    required this.servingUnit,
  });

  final String draftItemId;
  final String foodItemId;
  final String name;
  final double calories;
  final double servingAmount;
  final String servingUnit;

  factory FoodMatchConflict.fromJson(Map<String, dynamic> json) {
    return FoodMatchConflict(
      draftItemId: json['draft_item_id'] as String? ?? '',
      foodItemId: json['food_item_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      calories: healthDouble(json['calories']),
      servingAmount: healthDouble(json['serving_amount']),
      servingUnit: json['serving_unit'] as String? ?? 'unit',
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

class MealIntakeResult {
  const MealIntakeResult({required this.draft, this.geminiError});

  final MealDraft draft;
  final String? geminiError;
}
