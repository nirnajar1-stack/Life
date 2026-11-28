import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/monthly_budget_behavior_bucket_model.dart';
import '../models/monthly_budget_model.dart';
import '../models/monthly_budget_summary_model.dart';

class MonthlyBudgetRepository {
  MonthlyBudgetRepository(this._client);

  final SupabaseClient _client;

  static const String _budgets = 'monthly_budgets';
  static const String _summaries = 'monthly_budget_summary';
  static const String _buckets = 'monthly_budget_behavior_buckets';

  Future<List<MonthlyBudgetModel>> getBudgetsForMonth({
    required int year,
    required int month,
  }) async {
    try {
      final List<Map<String, dynamic>> rows = await _client
          .from(_budgets)
          .select()
          .eq('year', year)
          .eq('month', month)
          .order('category');

      return rows.map(MonthlyBudgetModel.fromJson).toList();
    } catch (error, stackTrace) {
      developer.log(
        'Failed to fetch monthly budgets',
        name: 'MonthlyBudgetRepository.getBudgetsForMonth',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<MonthlyBudgetSummaryModel?> getSummaryForMonth({
    required int year,
    required int month,
  }) async {
    try {
      final rows = await _client
          .from(_summaries)
          .select()
          .eq('year', year)
          .eq('month', month)
          .limit(1);
      final list = rows as List;
      if (list.isEmpty) return null;
      return MonthlyBudgetSummaryModel.fromJson(
        Map<String, dynamic>.from(list.first as Map),
      );
    } catch (error, stackTrace) {
      developer.log(
        'Failed to fetch monthly budget summary',
        name: 'MonthlyBudgetRepository.getSummaryForMonth',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<List<MonthlyBudgetSummaryModel>> getSummariesInRange({
    required DateTime from,
    required DateTime toInclusive,
  }) async {
    try {
      final rows = await _client
          .from(_summaries)
          .select()
          .order('year')
          .order('month');
      return (rows as List)
          .map(
            (row) => MonthlyBudgetSummaryModel.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .where((s) {
            final key = DateTime(s.year, s.month);
            return !key.isBefore(DateTime(from.year, from.month)) &&
                !key.isAfter(DateTime(toInclusive.year, toInclusive.month));
          })
          .toList();
    } catch (error, stackTrace) {
      developer.log(
        'Failed to fetch budget summaries range',
        name: 'MonthlyBudgetRepository.getSummariesInRange',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<List<MonthlyBudgetBehaviorBucketModel>> getBehaviorBucketsForMonth({
    required int year,
    required int month,
  }) async {
    try {
      final List<Map<String, dynamic>> rows = await _client
          .from(_buckets)
          .select()
          .eq('year', year)
          .eq('month', month)
          .order('bucket_key');
      return rows.map(MonthlyBudgetBehaviorBucketModel.fromJson).toList();
    } catch (error, stackTrace) {
      developer.log(
        'Failed to fetch behavior buckets',
        name: 'MonthlyBudgetRepository.getBehaviorBucketsForMonth',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<MonthlyBudgetModel> upsertBudget({
    required int year,
    required int month,
    required String category,
    required double budgetAmount,
    bool? rollover,
  }) async {
    try {
      final payload = <String, dynamic>{
        'year': year,
        'month': month,
        'category': category.trim(),
        'budget_amount': budgetAmount,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (rollover != null) payload['rollover'] = rollover;

      final row = await _client
          .from(_budgets)
          .upsert(
            payload,
            onConflict: 'year,month,category',
          )
          .select()
          .single();
      return MonthlyBudgetModel.fromJson(row);
    } catch (error, stackTrace) {
      developer.log(
        'Failed to upsert monthly budget',
        name: 'MonthlyBudgetRepository.upsertBudget',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> deleteBudget(String id) async {
    try {
      await _client.from(_budgets).delete().eq('id', id);
    } catch (error, stackTrace) {
      developer.log(
        'Failed to delete monthly budget',
        name: 'MonthlyBudgetRepository.deleteBudget',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Copies category budgets from [source] into [target].
  ///
  /// Existing target categories are skipped unless [overwriteExisting] is true.
  /// Never mutates historical source rows (rollover stays dynamic).
  Future<({int copied, int skipped})> copyBudgets({
    required int sourceYear,
    required int sourceMonth,
    required int targetYear,
    required int targetMonth,
    bool overwriteExisting = false,
  }) async {
    final source = await getBudgetsForMonth(
      year: sourceYear,
      month: sourceMonth,
    );
    final target = await getBudgetsForMonth(
      year: targetYear,
      month: targetMonth,
    );
    final existing = {for (final b in target) b.category};

    var copied = 0;
    var skipped = 0;

    for (final row in source) {
      if (existing.contains(row.category) && !overwriteExisting) {
        skipped++;
        continue;
      }
      await upsertBudget(
        year: targetYear,
        month: targetMonth,
        category: row.category,
        budgetAmount: row.budgetAmount,
        rollover: row.rollover,
      );
      copied++;
    }

    return (copied: copied, skipped: skipped);
  }
}
