import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/health_day.dart';
import '../models/food_item_model.dart';
import '../models/health_today_summary.dart';
import '../models/meal_draft_model.dart';
import '../models/meal_log_model.dart';
import '../models/meal_package_model.dart';
import '../models/nutrition_target_model.dart';

class HealthRepository {
  HealthRepository(this._client);

  final SupabaseClient _client;

  bool get hasSession => _client.auth.currentSession != null;

  Future<HealthTodaySummary> fetchToday() async {
    _requireSession();
    final day = healthTodayIso();
    final mealRows = await _client
        .from('meal_logs')
        .select()
        .eq('eaten_on', day)
        .order('eaten_at');
    final meals = (mealRows as List)
        .map((row) => MealLog.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
    final target = await fetchActiveTarget(day);
    return HealthTodaySummary(
      day: day,
      meals: meals,
      calories: meals.fold(0, (sum, meal) => sum + meal.totalCalories),
      proteinG: meals.fold(0, (sum, meal) => sum + meal.totalProteinG),
      carbsG: meals.fold(0, (sum, meal) => sum + meal.totalCarbsG),
      fatG: meals.fold(0, (sum, meal) => sum + meal.totalFatG),
      fiberG: meals.fold(0, (sum, meal) => sum + meal.totalFiberG),
      target: target,
    );
  }

  Future<NutritionTarget?> fetchActiveTarget([String? day]) async {
    _requireSession();
    final onDay = day ?? healthTodayIso();
    final rows = await _client
        .from('nutrition_targets')
        .select()
        .lte('effective_from', onDay)
        .order('effective_from', ascending: false)
        .limit(1);
    final list = rows as List;
    if (list.isEmpty) return null;
    return NutritionTarget.fromJson(
        Map<String, dynamic>.from(list.first as Map));
  }

  Future<List<FoodItem>> fetchFoods({bool includeArchived = false}) async {
    _requireSession();
    var query = _client.from('food_items').select();
    if (!includeArchived) query = query.eq('archived', false);
    final rows = await query.order('name');
    return (rows as List)
        .map((row) => FoodItem.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<List<MealPackage>> fetchPackages(
      {bool includeArchived = false}) async {
    _requireSession();
    var query = _client.from('meal_packages').select();
    if (!includeArchived) query = query.eq('archived', false);
    final rows = await query.order('name');
    final packages = (rows as List)
        .map((row) =>
            MealPackage.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
    if (packages.isEmpty) return packages;

    final itemRows = await _client
        .from('meal_package_items')
        .select()
        .inFilter('package_id', packages.map((item) => item.id).toList())
        .order('sort_order');
    final items = (itemRows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    return [
      for (final mealPackage in packages)
        mealPackage.copyWith(
          items: items
              .where((item) => item['package_id'] == mealPackage.id)
              .map(MealPackageItem.fromJson)
              .toList(),
        ),
    ];
  }

  Future<void> quickAddFood(String foodItemId) async {
    _requireSession();
    await _client.rpc(
      'health_quick_add_food',
      params: {'p_food_item_id': foodItemId, 'p_quantity': 1},
    );
  }

  Future<void> quickAddPackage(String packageId) async {
    _requireSession();
    await _client.rpc(
      'health_quick_add_package',
      params: {'p_package_id': packageId},
    );
  }

  Future<FoodItem> saveFood(FoodItem food) async {
    _requireSession();
    if (food.id.isEmpty) {
      final row = await _client
          .from('food_items')
          .insert({...food.toWriteJson(), 'source': 'manual'})
          .select()
          .single();
      return FoodItem.fromJson(Map<String, dynamic>.from(row));
    }
    final row = await _client
        .from('food_items')
        .update(food.toWriteJson())
        .eq('id', food.id)
        .select()
        .single();
    return FoodItem.fromJson(Map<String, dynamic>.from(row));
  }

  Future<void> archiveFood(String id) async {
    _requireSession();
    await _client.from('food_items').update({'archived': true}).eq('id', id);
  }

  Future<void> verifyFood(String id) async {
    _requireSession();
    await _client.rpc('health_verify_food', params: {'p_food_id': id});
  }

  Future<MealPackage> savePackage({
    String? packageId,
    required String name,
    String? mealType,
    String? description,
    required bool isFavorite,
    required List<MealPackageItem> items,
    bool createFoods = false,
  }) async {
    _requireSession();
    final result = await _client.rpc(
      'health_save_package',
      params: {
        'p_name': name,
        'p_items': items.map((item) => item.toRpcJson()).toList(),
        'p_package_id': packageId,
        'p_meal_type': mealType,
        'p_description': description,
        'p_is_favorite': isFavorite,
        'p_create_foods': createFoods,
      },
    );
    final payload = Map<String, dynamic>.from(result as Map);
    final packageJson = Map<String, dynamic>.from(payload['package'] as Map);
    packageJson['items'] = payload['items'];
    return MealPackage.fromJson(packageJson);
  }

  Future<void> archivePackage(String id) async {
    _requireSession();
    await _client.from('meal_packages').update({'archived': true}).eq('id', id);
  }

  Future<NutritionTarget> saveTargetForToday({
    required double calories,
    required double proteinG,
    required double carbsG,
    required double fatG,
    required double fiberG,
  }) async {
    _requireSession();
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('health data requires a signed-in session');
    }
    final row = await _client
        .from('nutrition_targets')
        .upsert(
          {
            'user_id': userId,
            'effective_from': healthTodayIso(),
            'calories_target': calories,
            'protein_target_g': proteinG,
            'carbs_target_g': carbsG,
            'fat_target_g': fatG,
            'fiber_target_g': fiberG,
          },
          onConflict: 'user_id,effective_from',
        )
        .select()
        .single();
    return NutritionTarget.fromJson(Map<String, dynamic>.from(row));
  }

  Future<List<MealDraft>> fetchOpenDrafts() async {
    _requireSession();
    final rows = await _client
        .from('meal_drafts')
        .select()
        .eq('status', 'open')
        .order('created_at', ascending: false);
    final drafts = (rows as List)
        .map((row) => MealDraft.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
    if (drafts.isEmpty) return drafts;

    final itemRows = await _client
        .from('meal_draft_items')
        .select()
        .inFilter('meal_draft_id', drafts.map((draft) => draft.id).toList())
        .order('sort_order');
    final items = (itemRows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    return [
      for (final draft in drafts)
        MealDraft.fromJson({
          'id': draft.id,
          'status': draft.status,
          'name': draft.name,
          'meal_type': draft.mealType,
          'meal_type_source': draft.mealTypeSource,
          'eaten_at': draft.eatenAt.toIso8601String(),
          'raw_text': draft.rawText,
          'requires_confirmation': draft.requiresConfirmation,
          'can_commit': draft.items.every((item) =>
              item.resolved && item.nutrientsComplete && !item.needsReview),
          'block_reason': draft.blockReason,
          'matched_package_id': draft.matchedPackageId,
          'items': items
              .where((item) => item['meal_draft_id'] == draft.id)
              .map((item) {
                final meta = item['food_item_draft'];
                final merged = {
                  ...item,
                  if (meta is Map) ...Map<String, dynamic>.from(meta),
                };
                merged['resolved'] = item['food_item_id'] != null ||
                    (item['calories'] != null && item['needs_review'] != true);
                return merged;
              })
              .toList(),
        }),
    ];
  }

  Future<MealDraft> readDraft(String draftId) async {
    _requireSession();
    final payload = await _invoke('health-draft', {
      'action': 'read',
      'draft_id': draftId,
    });
    return MealDraft.fromJson(
      Map<String, dynamic>.from(payload['draft'] as Map),
    );
  }

  Future<MealIntakeResult> intakeFreeText(String rawText) async {
    _requireSession();
    final payload = await _invoke('health-intake', {'raw_text': rawText});
    final gemini = payload['gemini'];
    final geminiError = gemini is Map && gemini['ok'] != true
        ? gemini['error']?.toString()
        : null;
    return MealIntakeResult(
      draft: MealDraft.fromJson(
        Map<String, dynamic>.from(payload['draft'] as Map),
      ),
      geminiError: geminiError,
    );
  }

  Future<MealDraft> updateDraft({
    required String draftId,
    required String name,
    String? mealType,
    required List<MealDraftItem> items,
    DateTime? eatenAt,
  }) async {
    _requireSession();
    final payload = await _invoke('health-draft', {
      'action': 'update',
      'draft_id': draftId,
      'name': name,
      if (mealType != null) 'meal_type': mealType,
      if (eatenAt != null) 'eaten_at': eatenAt.toUtc().toIso8601String(),
      'items': items.map((item) => item.toUpdateJson()).toList(),
    });
    return MealDraft.fromJson(
      Map<String, dynamic>.from(payload['draft'] as Map),
    );
  }

  Future<Map<String, dynamic>> telegramStatus() async {
    _requireSession();
    final row = await _client.rpc('health_telegram_status');
    return Map<String, dynamic>.from(row as Map);
  }

  Future<Map<String, dynamic>> createTelegramLinkCode() async {
    _requireSession();
    final row = await _client.rpc('health_create_telegram_link_code');
    return Map<String, dynamic>.from(row as Map);
  }

  Future<Map<String, dynamic>> setTelegramEnabled(bool enabled) async {
    _requireSession();
    final row = await _client.rpc(
      'health_set_telegram_enabled',
      params: {'p_enabled': enabled},
    );
    return Map<String, dynamic>.from(row as Map);
  }

  Future<void> unlinkTelegram() async {
    _requireSession();
    await _client.rpc('health_unlink_telegram');
  }

  Future<void> discardDraft(String draftId) async {
    _requireSession();
    await _invoke('health-draft', {
      'action': 'discard',
      'draft_id': draftId,
    });
  }

  Future<MealCommitResult> commitDraft(
    String draftId, {
    List<String> saveItemIds = const [],
    List<Map<String, String>> acceptLinks = const [],
  }) async {
    _requireSession();
    final payload = await _invoke('health-commit', {
      'draft_id': draftId,
      'save_item_ids': saveItemIds,
      'accept_links': acceptLinks,
    });
    return MealCommitResult.fromJson(payload);
  }

  Future<void> dismissPackageSuggestion(String patternKey) async {
    _requireSession();
    await _invoke('health-draft', {
      'action': 'dismiss_package_suggestion',
      'pattern_key': patternKey,
    });
  }

  Future<void> linkSavedPackage({
    required String patternKey,
    required String packageId,
  }) async {
    _requireSession();
    await _invoke('health-draft', {
      'action': 'link_saved_package',
      'pattern_key': patternKey,
      'package_id': packageId,
    });
  }

  Future<Map<String, dynamic>> _invoke(
    String name,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client.functions.invoke(name, body: body);
      return _payloadFrom(response.data);
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map) {
        final payload = Map<String, dynamic>.from(details);
        throw HealthFunctionException(
          (payload['error'] ?? error.reasonPhrase ?? 'function_failed')
              .toString(),
          draft: payload['draft'] is Map
              ? MealDraft.fromJson(
                  Map<String, dynamic>.from(payload['draft'] as Map),
                )
              : null,
          conflicts: payload['conflicts'] is List
              ? (payload['conflicts'] as List)
                  .map((item) => FoodMatchConflict.fromJson(
                        Map<String, dynamic>.from(item as Map),
                      ))
                  .toList()
              : const [],
        );
      }
      throw HealthFunctionException(error.reasonPhrase ?? 'function_failed');
    }
  }

  Map<String, dynamic> _payloadFrom(dynamic data) {
    if (data is Map) {
      final payload = Map<String, dynamic>.from(data);
      if (payload['error'] != null &&
          payload['draft'] == null &&
          payload['meal_log'] == null) {
        throw HealthFunctionException(payload['error'].toString());
      }
      return payload;
    }
    throw StateError('health function returned an unexpected payload');
  }

  void _requireSession() {
    if (!hasSession) {
      throw StateError('health data requires a signed-in session');
    }
  }
}

class HealthFunctionException implements Exception {
  HealthFunctionException(this.code, {this.draft, this.conflicts = const []});

  final String code;
  final MealDraft? draft;
  final List<FoodMatchConflict> conflicts;

  @override
  String toString() => code;
}
