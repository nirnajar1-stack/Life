import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/providers/health_providers.dart';
import '../screens/meal_draft_review_screen.dart';

class HealthFreeTextBar extends ConsumerStatefulWidget {
  const HealthFreeTextBar({
    super.key,
    this.fieldKey = const Key('health-free-text'),
    this.submitKey = const Key('health-free-text-submit'),
    this.submitIdentifier = 'health-free-text-submit',
  });

  final Key fieldKey;
  final Key submitKey;
  final String submitIdentifier;

  @override
  ConsumerState<HealthFreeTextBar> createState() => _HealthFreeTextBarState();
}

class _HealthFreeTextBarState extends ConsumerState<HealthFreeTextBar> {
  final _controller = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final draft = await ref.read(healthActionsProvider).intakeFreeText(text);
      if (!mounted) return;
      _controller.clear();
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MealDraftReviewScreen(draft: draft),
        ),
      );
      await ref.read(healthActionsProvider).reloadHealth();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('פענוח הטקסט נכשל: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: widget.fieldKey,
            controller: _controller,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'מה אכלת?',
              hintText: 'למשל בננה וחלב',
            ),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          identifier: widget.submitIdentifier,
          button: true,
          child: FilledButton(
            key: widget.submitKey,
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? '...' : 'פענח'),
          ),
        ),
      ],
    );
  }
}
