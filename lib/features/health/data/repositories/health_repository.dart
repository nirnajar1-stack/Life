import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/health_day.dart';
import '../models/food_item_model.dart';
import '../models/health_extras.dart';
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
    var query = _client.from('food_items').select('*, food_item_conversions(*)');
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

  /// Returns the id of the created meal.
  Future<String> quickAddFood(String foodItemId,
      {double quantity = 1, DateTime? eatenAt, String? mealType}) {
    return _quickAdd('food',
        {'p_food_item_id': foodItemId, 'p_quantity': quantity}, eatenAt, mealType);
  }

  Future<String> quickAddPackage(String packageId, {DateTime? eatenAt, String? mealType}) {
    return _quickAdd('package', {'p_package_id': packageId}, eatenAt, mealType);
  }

  Future<String> _quickAdd(String kind, Map<String, dynamic> params, DateTime? eatenAt,
      String? mealType) async {
    _requireSession();
    final result = await _writeOnce(kind, {
      ...params,
      if (eatenAt != null) 'p_eaten_at': eatenAt.toUtc().toIso8601String(),
      if (mealType != null) 'p_meal_type': mealType,
    });
    return ((result as Map)['meal_log'] as Map)['id'] as String;
  }

  /// Request ids of writes whose outcome is unknown, so a retry cannot save twice.
  final _unsettled = <String, String>{};

  Future<dynamic> _writeOnce(String kind, Map<String, dynamic> args) async {
    final key = jsonEncode([kind, args]);
    final id = _unsettled[key] ??= _uuid();
    try {
      final result = await _client.rpc('health_write_once',
          params: {'p_request_id': id, 'p_kind': kind, 'p_args': args});
      _unsettled.remove(key);
      return result;
    } on PostgrestException {
      _unsettled.remove(key);
      rethrow;
    }
  }

  static String _uuid() {
    final rnd = Random.secure();
    final b = List.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Meals with their items between two dates, inclusive.
  Future<List<MealLog>> fetchMeals(String from, String to) async {
    _requireSession();
    const page = 500;
    final meals = <MealLog>[];
    for (var start = 0;; start += page) {
      final rows = await _client
          .from('meal_logs')
          .select('*, meal_log_items(*)')
          .gte('eaten_on', from)
          .lte('eaten_on', to)
          .order('eaten_at', ascending: true)
          .order('id')
          .order('created_at', ascending: true, referencedTable: 'meal_log_items')
          .range(start, start + page - 1);
      meals.addAll(rows.map(MealLog.fromJson));
      if (rows.length < page) return meals;
    }
  }

  Future<List<NutritionTarget>> fetchTargets() async {
    _requireSession();
    final rows = await _client
        .from('nutrition_targets')
        .select()
        .order('effective_from', ascending: false);
    return rows.map(NutritionTarget.fromJson).toList();
  }

  Future<HealthPreferences> fetchPreferences() async {
    _requireSession();
    final row = await _client.from('health_preferences').select().maybeSingle();
    return row == null ? const HealthPreferences() : HealthPreferences.fromJson(row);
  }

  Future<void> savePreferences(HealthPreferences prefs) async {
    _requireSession();
    await _client.from('health_preferences').upsert(
        {'user_id': _client.auth.currentUser!.id, ...prefs.toJson()});
  }

  Future<void> setFoodFavorite(String id, bool favorite) async {
    _requireSession();
    await _client.from('food_items').update({'is_favorite': favorite}).eq('id', id);
  }

  Future<void> saveConversions(String foodId, List<FoodConversion> conversions) async {
    _requireSession();
    await _client.rpc('health_replace_conversions', params: {
      'p_food_id': foodId,
      'p_conversions': [for (final c in conversions) c.toJson()],
    });
  }

  Future<void> deleteMeal(String mealId) async {
    _requireSession();
    await _invoke('health-draft', {'action': 'delete_meal', 'meal_log_id': mealId});
  }

  Future<MealDraft> draftFromMeal(String mealId, {required bool edit, DateTime? eatenAt}) =>
      _draftCall('health-draft', {
        'action': 'from_meal',
        'meal_log_id': mealId,
        'mode': edit ? 'edit' : 'duplicate',
        ..._when(eatenAt, null),
      });

  Future<MealDraft> createDraft({
    String? name,
    List<MealDraftItem> items = const [],
    String? packageId,
    DateTime? eatenAt,
    String? mealType,
  }) =>
      _draftCall('health-draft', {
        'action': 'create',
        if (name != null) 'name': name,
        if (packageId != null) 'package_id': packageId,
        'items': [for (final i in items) i.toUpdateJson()],
        ..._when(eatenAt, mealType),
      });

  Future<bool> fetchAiAvailable() async {
    _requireSession();
    final payload = await _invoke('health-intake', {'action': 'capabilities'});
    return payload['ai'] == true;
  }

  Future<MealDraft> draftFromPhoto(Uint8List bytes, String mime,
          {DateTime? eatenAt, String? mealType}) =>
      _draftCall('health-intake', {
        'action': 'photo',
        'media': {'mime_type': mime, 'data': base64Encode(bytes)},
        ..._when(eatenAt, mealType),
      });

  Future<ScannedProduct> scanLabel(Uint8List bytes, String mime) => _product({
        'action': 'label',
        'media': {'mime_type': mime, 'data': base64Encode(bytes)},
      });

  Future<ScannedProduct> lookupBarcode(String barcode) =>
      _product({'action': 'barcode', 'barcode': barcode});

  Future<AgentReply> askAgent(String message,
      {String? draftId, Map<String, dynamic>? previous}) async {
    _requireSession();
    return AgentReply.fromJson(await _invoke('health-intake', {
      'action': 'agent',
      'message': message,
      if (draftId != null) 'draft_id': draftId,
      if (previous != null) 'previous': previous,
    }));
  }

  Map<String, dynamic> _when(DateTime? eatenAt, String? mealType) => {
        if (eatenAt != null) 'eaten_at': eatenAt.toUtc().toIso8601String(),
        if (mealType != null) 'meal_type': mealType,
      };

  Future<MealDraft> _draftCall(String fn, Map<String, dynamic> body) async {
    _requireSession();
    final payload = await _invoke(fn, body);
    return MealDraft.fromJson(Map<String, dynamic>.from(payload['draft'] as Map));
  }

  Future<ScannedProduct> _product(Map<String, dynamic> body) async {
    _requireSession();
    final payload = await _invoke('health-intake', body);
    return ScannedProduct.fromJson(Map<String, dynamic>.from(payload['product'] as Map));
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

  Future<void> archiveFood(String id, {bool archived = true}) async {
    _requireSession();
    await _client.from('food_items').update({'archived': archived}).eq('id', id);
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
    final result = await _writeOnce(
      'save_package',
      {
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

  Future<void> archivePackage(String id, {bool archived = true}) async {
    _requireSession();
    await _client.from('meal_packages').update({'archived': archived}).eq('id', id);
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
          'source': draft.source,
          'replaces_meal_log_id': draft.replacesMealLogId,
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

  Future<MealIntakeResult> intakeFreeText(String rawText,
      {DateTime? eatenAt, String? mealType}) async {
    _requireSession();
    final payload = await _invoke(
        'health-intake', {'raw_text': rawText, ..._when(eatenAt, mealType)});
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
