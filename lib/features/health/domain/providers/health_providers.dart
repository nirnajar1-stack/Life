import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/auth_providers.dart';
import '../../../../core/supabase/supabase_providers.dart';
import '../../data/models/food_item_model.dart';
import '../../data/models/health_today_summary.dart';
import '../../data/models/meal_package_model.dart';
import '../../data/models/nutrition_target_model.dart';
import '../../data/repositories/health_repository.dart';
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

final healthQuickAddItemsProvider =
    Provider<AsyncValue<List<QuickAddItem>>>((ref) {
  final foods = ref.watch(healthFoodsProvider);
  final packages = ref.watch(healthPackagesProvider);
  if (foods.isLoading || packages.isLoading) {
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

final healthActionsProvider = Provider<HealthActions>((ref) {
  return HealthActions(ref);
});

class HealthActions {
  HealthActions(this._ref);

  final Ref _ref;

  HealthRepository get _repo => _ref.read(healthRepositoryProvider);

  Future<void> quickAdd(QuickAddItem item) async {
    if (item.kind == QuickAddKind.food) {
      await _repo.quickAddFood(item.id);
    } else {
      await _repo.quickAddPackage(item.id);
    }
    await reloadHealth();
  }

  Future<void> reloadHealth() async {
    _ref.invalidate(healthTodayProvider);
    _ref.invalidate(healthFoodsProvider);
    _ref.invalidate(healthPackagesProvider);
    await Future.wait([
      _ref.read(healthTodayProvider.future),
      _ref.read(healthFoodsProvider.future),
      _ref.read(healthPackagesProvider.future),
    ]);
  }

  Future<void> saveFood(FoodItem food) async {
    await _repo.saveFood(food);
    await reloadHealth();
  }

  Future<void> archiveFood(String id) async {
    await _repo.archiveFood(id);
    await reloadHealth();
  }

  Future<void> savePackage({
    String? packageId,
    required String name,
    String? mealType,
    required bool isFavorite,
    required List<MealPackageItem> items,
  }) async {
    await _repo.savePackage(
      packageId: packageId,
      name: name,
      mealType: mealType,
      isFavorite: isFavorite,
      items: items,
    );
    await reloadHealth();
  }

  Future<void> archivePackage(String id) async {
    await _repo.archivePackage(id);
    await reloadHealth();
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
    await reloadHealth();
  }
}
