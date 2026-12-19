import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/providers/health_providers.dart';
import '../widgets/health_auth_gate.dart';

class HealthTargetsScreen extends ConsumerStatefulWidget {
  const HealthTargetsScreen({super.key});

  @override
  ConsumerState<HealthTargetsScreen> createState() =>
      _HealthTargetsScreenState();
}

class _HealthTargetsScreenState extends ConsumerState<HealthTargetsScreen> {
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _fiber = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  var _filled = false;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _calories.dispose();
    _protein.dispose();
    _fiber.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final calories = double.tryParse(_calories.text.trim());
    final protein = double.tryParse(_protein.text.trim());
    final fiber = double.tryParse(_fiber.text.trim());
    final carbs = double.tryParse(_carbs.text.trim());
    final fat = double.tryParse(_fat.text.trim());
    if ([calories, protein, fiber, carbs, fat]
        .any((value) => value == null || value < 0)) {
      setState(() {
        _saving = false;
        _error = 'יש למלא את כל היעדים במספרים חיוביים';
      });
      return;
    }
    try {
      await ref.read(healthActionsProvider).saveTarget(
            calories: calories!,
            proteinG: protein!,
            fiberG: fiber!,
            carbsG: carbs!,
            fatG: fat!,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      setState(() => _error = 'שמירת היעד נכשלה');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(healthTodayProvider).valueOrNull;
    final target = today?.target;
    if (!_filled && today != null) {
      _filled = true;
      if (target != null) {
        _calories.text = target.caloriesTarget.toString();
        _protein.text = target.proteinTargetG.toString();
        _fiber.text = target.fiberTargetG.toString();
        _carbs.text = target.carbsTargetG.toString();
        _fat.text = target.fatTargetG.toString();
      }
    }

    return HealthAuthGate(
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(title: const Text('יעדי תזונה')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              target == null ? 'הגדרת יעד ראשון להיום' : 'שינוי יעד מהיום',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 8),
            const Text('שינוי יעד לא משנה נתוני עבר.'),
            const SizedBox(height: 16),
            _field(_calories, 'קלוריות', 'health-target-calories'),
            _field(_protein, 'חלבון', 'health-target-protein'),
            _field(_fiber, 'סיבים', 'health-target-fiber'),
            _field(_carbs, 'פחמימות', 'health-target-carbs'),
            _field(_fat, 'שומן', 'health-target-fat'),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: 16),
            Semantics(
              identifier: 'health-target-save',
              button: true,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'שומר...' : 'שמור יעד'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label, String key) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: Key(key),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
