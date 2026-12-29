import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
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
  var _cancelled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _cancelled = false;
    });
    try {
      final intake = await ref.read(healthActionsProvider).intakeFreeText(text);
      if (!mounted) return;
      if (_cancelled) {
        await ref.read(healthActionsProvider).discardDraft(intake.draft.id);
        return;
      }
      _controller.clear();
      await openReview(context, ref, intake.draft, notice: geminiNotice(intake.geminiError));
    } catch (error) {
      if (!mounted || _cancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(healthError(error))),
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
            child: Text(_busy ? 'מנתח…' : 'המשך'),
          ),
        ),
        if (_busy)
          TextButton(
            key: const Key('health-free-text-cancel'),
            onPressed: () => setState(() => _cancelled = true),
            child: const Text('ביטול'),
          ),
      ],
    );
  }
}
