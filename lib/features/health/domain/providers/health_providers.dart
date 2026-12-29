import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/auth_providers.dart';
import '../../../../core/supabase/supabase_providers.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/health_extras.dart';
import '../../data/models/health_today_summary.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/meal_log_model.dart';
import '../../data/models/meal_package_model.dart';
import '../../data/models/nutrition_target_model.dart';
import '../../data/repositories/health_repository.dart';
import '../health_analytics.dart';
import '../health_day.dart';
import '../quick_add_ranker.dart';

final healthRepositoryProvider = Provider<HealthRepository>((ref) {
  return HealthRepository(ref.watch(supabaseClientProvider));
});

final healthTodayProvider = FutureProvider<HealthTodaySummary?>((ref) async {
  final session = ref.watch(currentAuthSessionProvider);
  if (session == null) return null;
  return ref.watch(healthRepositoryProvider).fetchToday();
});

final healthFoodsProvider = FutureProvider<List<FoodItem>>((ref) async {
  final session = ref.watch(currentAuthSessionProvider);
  if (session == null) return const [];
  return ref.watch(healthRepositoryProvider).fetchFoods();
});

final healthPackagesProvider = FutureProvider<List<MealPackage>>((ref) async {
  final session = ref.watch(currentAuthSessionProvider);
  if (session == null) return const [];
  return ref.watch(healthRepositoryProvider).fetchPackages();
});

final healthOpenDraftsProvider = FutureProvider<List<MealDraft>>((ref) async {
  final session = ref.watch(currentAuthSessionProvider);
  if (session == null) return const [];
  return ref.watch(healthRepositoryProvider).fetchOpenDrafts();
});

final healthQuickAddItemsProvider =
    Provider<AsyncValue<List<QuickAddItem>>>((ref) {
  final foods = ref.watch(healthFoodsProvider);
  final packages = ref.watch(healthPackagesProvider);
  if ((foods.isLoading && !foods.hasValue) || (packages.isLoading && !packages.hasValue)) {
    return const AsyncLoading();
  }
  if (foods.hasError) {
    return AsyncError(foods.error!, foods.stackTrace ?? StackTrace.empty);
  }
  if (packages.hasError) {
    return AsyncError(packages.error!, packages.stackTrace ?? StackTrace.empty);
  }
  return AsyncData(
    rankQuickAddItems(
      foods: foods.valueOrNull ?? const [],
      packages: packages.valueOrNull ?? const [],
    ),
  );
});

final healthActiveTargetProvider = Provider<NutritionTarget?>((ref) {
  return ref.watch(healthTodayProvider).valueOrNull?.target;
});

final healthTelegramStatusProvider =
    FutureProvider<Map<String, dynamic>?>((ref) async {
  final session = ref.watch(currentAuthSessionProvider);
  if (session == null) return null;
  return ref.watch(healthRepositoryProvider).telegramStatus();
});

typedef HealthRange = ({String from, String to});

final healthMealsProvider =
    FutureProvider.family<List<MealLog>, HealthRange>((ref, range) async {
  if (ref.watch(currentAuthSessionProvider) == null) return const [];
  return ref.watch(healthRepositoryProvider).fetchMeals(range.from, range.to);
});

final healthTargetsProvider = FutureProvider<List<NutritionTarget>>((ref) async {
  if (ref.watch(currentAuthSessionProvider) == null) return const [];
  return ref.watch(healthRepositoryProvider).fetchTargets();
});

final healthPreferencesProvider = FutureProvider<HealthPreferences>((ref) async {
  if (ref.watch(currentAuthSessionProvider) == null) return const HealthPreferences();
  return ref.watch(healthRepositoryProvider).fetchPreferences();
});

/// Whether the server can read photos and labels. Hidden until confirmed.
final healthAiAvailableProvider = FutureProvider<bool>((ref) async {
  if (ref.watch(currentAuthSessionProvider) == null) return false;
  try {
    return await ref.watch(healthRepositoryProvider).fetchAiAvailable();
  } catch (_) {
    return false;
  }
});

/// One entry per calendar day, each with the target that applied then.
final healthDaysProvider =
    Provider.family<AsyncValue<List<DayStats>>, HealthRange>((ref, range) {
  final meals = ref.watch(healthMealsProvider(range));
  final targets = ref.watch(healthTargetsProvider);
  for (final v in <AsyncValue<Object>>[meals, targets]) {
    if (v.hasError && !v.isLoading) return AsyncError(v.error!, v.stackTrace!);
  }
  if (!meals.hasValue || !targets.hasValue) return const AsyncLoading();
  return AsyncData(dayStats(meals.requireValue, targets.requireValue, range.from, range.to));
});

final healthActionsProvider = Provider<HealthActions>((ref) {
  return HealthActions(ref);
});

class HealthActions {
  HealthActions(this._ref);

  final Ref _ref;

  HealthRepository get _repo => _ref.read(healthRepositoryProvider);

  HealthRepository get repo => _repo;

  Future<String> quickAdd(QuickAddItem item, {DateTime? eatenAt, String? mealType}) async {
    final type = mealType ?? healthMealTypeAt(eatenAt ?? DateTime.now());
    final String id;
    if (item.kind == QuickAddKind.food) {
      final foods = _ref.read(healthFoodsProvider).valueOrNull ?? const <FoodItem>[];
      final food = foods.where((f) => f.id == item.id).firstOrNull;
      id = await _repo.quickAddFood(item.id,
          quantity: food == null ? 1 : food.usualAmount / food.servingAmount,
          eatenAt: eatenAt,
          mealType: type);
    } else {
      id = await _repo.quickAddPackage(item.id, eatenAt: eatenAt, mealType: mealType);
    }
    await _refresh();
    return id;
  }

  /// The write already succeeded, so a failed refresh must not report failure.
  Future<void> _refresh() async {
    try {
      await reloadHealth();
    } catch (_) {}
  }

  void retry() {
    _ref.invalidate(healthPreferencesProvider);
    _ref.invalidate(healthAiAvailableProvider);
    _refresh();
  }

  /// Logs a copy of a past meal in one step. Returns the new meal's id.
  Future<String> repeatMeal(String mealId, {DateTime? eatenAt}) async {
    final draft = await _repo.draftFromMeal(mealId, edit: false, eatenAt: eatenAt ?? DateTime.now());
    try {
      return (await commitDraft(draft.id)).mealLogId;
    } catch (_) {
      await discardDraft(draft.id).catchError((_) {});
      rethrow;
    }
  }

  Future<void> deleteMeal(String id) async {
    await _repo.deleteMeal(id);
    await _refresh();
  }

  Future<void> setFoodFavorite(FoodItem food) async {
    await _repo.setFoodFavorite(food.id, !food.isFavorite);
    _ref.invalidate(healthFoodsProvider);
    await _ref.read(healthFoodsProvider.future);
  }

  Future<void> savePreferences(HealthPreferences prefs) async {
    await _repo.savePreferences(prefs);
    _ref.invalidate(healthPreferencesProvider);
    await _ref.read(healthPreferencesProvider.future);
  }

  Future<MealDraft> createDraft({
    String? name,
    List<MealDraftItem> items = const [],
    String? packageId,
    DateTime? eatenAt,
    String? mealType,
  }) =>
      _repo.createDraft(
          name: name, items: items, packageId: packageId, eatenAt: eatenAt, mealType: mealType);

  Future<void> reloadHealth() async {
    _ref.invalidate(healthTodayProvider);
    _ref.invalidate(healthFoodsProvider);
    _ref.invalidate(healthPackagesProvider);
    _ref.invalidate(healthOpenDraftsProvider);
    _ref.invalidate(healthMealsProvider);
    _ref.invalidate(healthTargetsProvider);
    await Future.wait([
      _ref.read(healthTodayProvider.future),
      _ref.read(healthFoodsProvider.future),
      _ref.read(healthPackagesProvider.future),
      _ref.read(healthOpenDraftsProvider.future),
    ]);
  }

  Future<MealIntakeResult> intakeFreeText(String rawText,
      {DateTime? eatenAt, String? mealType}) {
    return _repo.intakeFreeText(rawText, eatenAt: eatenAt, mealType: mealType);
  }

  Future<MealDraft> readDraft(String draftId) {
    return _repo.readDraft(draftId);
  }

  Future<MealDraft> updateDraft({
    required String draftId,
    required String name,
    String? mealType,
    required List<MealDraftItem> items,
    DateTime? eatenAt,
  }) {
    return _repo.updateDraft(
      draftId: draftId,
      name: name,
      mealType: mealType,
      items: items,
      eatenAt: eatenAt,
    );
  }

  Future<void> discardDraft(String draftId) async {
    await _repo.discardDraft(draftId);
    _ref.invalidate(healthOpenDraftsProvider);
  }

  Future<MealCommitResult> commitDraft(
    String draftId, {
    List<String> saveItemIds = const [],
    List<Map<String, String>> acceptLinks = const [],
  }) async {
    final result = await _repo.commitDraft(
      draftId,
      saveItemIds: saveItemIds,
      acceptLinks: acceptLinks,
    );
    await _refresh();
    return result;
  }

  Future<void> dismissPackageSuggestion(String patternKey) {
    return _repo.dismissPackageSuggestion(patternKey);
  }

  Future<void> linkSavedPackage({
    required String patternKey,
    required String packageId,
  }) {
    return _repo.linkSavedPackage(patternKey: patternKey, packageId: packageId);
  }

  Future<FoodItem> saveFood(FoodItem food, {bool withConversions = false}) async {
    final saved = await _repo.saveFood(food);
    if (withConversions) await _repo.saveConversions(saved.id, food.conversions);
    await _refresh();
    return saved;
  }

  Future<void> saveConversions(String foodId, List<FoodConversion> conversions) async {
    await _repo.saveConversions(foodId, conversions);
    await _refresh();
  }

  Future<void> archiveFood(String id, {bool archived = true}) async {
    await _repo.archiveFood(id, archived: archived);
    await _refresh();
  }

  Future<void> verifyFood(String id) async {
    await _repo.verifyFood(id);
    await _refresh();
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
    final saved = await _repo.savePackage(
      packageId: packageId,
      name: name,
      mealType: mealType,
      description: description,
      isFavorite: isFavorite,
      items: items,
      createFoods: createFoods,
    );
    await _refresh();
    return saved;
  }

  Future<void> archivePackage(String id, {bool archived = true}) async {
    await _repo.archivePackage(id, archived: archived);
    await _refresh();
  }

  Future<Map<String, dynamic>> createTelegramLinkCode() async {
    final created = await _repo.createTelegramLinkCode();
    _ref.invalidate(healthTelegramStatusProvider);
    return created;
  }

  Future<void> setTelegramEnabled(bool enabled) async {
    await _repo.setTelegramEnabled(enabled);
    _ref.invalidate(healthTelegramStatusProvider);
  }

  Future<void> unlinkTelegram() async {
    await _repo.unlinkTelegram();
    _ref.invalidate(healthTelegramStatusProvider);
  }

  Future<void> saveTarget({
    required double calories,
    required double proteinG,
    required double carbsG,
    required double fatG,
    required double fiberG,
  }) async {
    await _repo.saveTargetForToday(
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      fiberG: fiberG,
    );
    await _refresh();
  }
}

class ChatMessage {
  const ChatMessage(this.text, {this.mine = false, this.draft});
  final String text;
  final bool mine;
  final MealDraft? draft;
}

class ChatState {
  const ChatState({this.messages = const [], this.busy = false, this.draftId, this.previous});
  final List<ChatMessage> messages;
  final bool busy;
  final String? draftId;
  final Map<String, dynamic>? previous;
}

final healthChatProvider = NotifierProvider<HealthChat, ChatState>(HealthChat.new);

/// Conversation with the nutrition agent, kept while the app is open.
class HealthChat extends Notifier<ChatState> {
  @override
  ChatState build() {
    ref.watch(currentAuthSessionProvider.select((s) => s?.user.id));
    return const ChatState();
  }

  Future<void> send(String text, String Function(Object) describe) async {
    if (state.busy || text.trim().isEmpty) return;
    final before = state;
    final messages = [...before.messages, ChatMessage(text.trim(), mine: true)];
    state = ChatState(messages: messages, busy: true, draftId: before.draftId, previous: before.previous);
    try {
      final r = await ref
          .read(healthRepositoryProvider)
          .askAgent(text.trim(), draftId: before.draftId, previous: before.previous);
      if (r.draft != null) ref.invalidate(healthOpenDraftsProvider);
      state = ChatState(
        messages: [...messages, ChatMessage(r.text, draft: r.draft)],
        draftId: r.draft?.id ?? before.draftId,
        previous: r.intent ?? before.previous,
      );
    } catch (e) {
      state = ChatState(
          messages: [...messages, ChatMessage(describe(e))], draftId: before.draftId, previous: before.previous);
    }
  }

  void clear() => state = const ChatState();
}
