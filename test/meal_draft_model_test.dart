import 'package:flutter_test/flutter_test.dart';
import 'package:life_app/features/health/data/models/meal_draft_model.dart';

void main() {
  test('maps draft payload and keeps confirmation separate from canCommit', () {
    final draft = MealDraft.fromJson({
      'id': 'draft-1',
      'status': 'open',
      'name': 'בננה',
      'meal_type': 'breakfast',
      'meal_type_source': 'time_suggestion',
      'eaten_at': '2026-12-19T06:00:00Z',
      'raw_text': 'בננה',
      'requires_confirmation': true,
      'can_commit': true,
      'block_reason': null,
      'items': [
        {
          'id': 'item-1',
          'name': 'בננה',
          'food_item_id': 'food-1',
          'quantity': 1,
          'serving_amount': 1,
          'serving_unit': 'unit',
          'calories': 105,
          'protein_g': 1.3,
          'carbs_g': 27,
          'fat_g': 0.4,
          'fiber_g': 3.1,
          'resolved': true,
          'reason': null,
          'candidates': [],
        },
      ],
    });

    expect(draft.requiresConfirmation, isTrue);
    expect(draft.canCommit, isTrue);
    expect(draft.mealTypeSource, 'time_suggestion');
    expect(draft.items.single.foodItemId, 'food-1');
    expect(draft.items.single.toUpdateJson()['serving_amount'], 1);
  });

  test('maps commit replay and package suggestion', () {
    final result = MealCommitResult.fromJson({
      'idempotent_replay': true,
      'draft_id': 'draft-1',
      'meal_log': {'id': 'meal-1'},
      'package_suggestion': {
        'pattern_key': 'pattern',
        'occurrence_count': 1,
        'prompt': 'save_as_package',
      },
    });

    expect(result.idempotentReplay, isTrue);
    expect(result.mealLogId, 'meal-1');
    expect(result.packageSuggestion?.occurrenceCount, 1);
  });
}
