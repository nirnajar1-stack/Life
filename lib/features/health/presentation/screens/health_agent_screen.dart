import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/meal_draft_model.dart';
import '../../data/models/nutrients.dart';
import '../../domain/draft_editing.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_meals.dart';
import '../widgets/health_ui.dart';

const _starters = [
  'איך אני ביחס ליעד החלבון שלי היום?',
  'סכם לי את התזונה של השבוע האחרון',
  'באילו ימים הגעתי ליעד הסיבים?',
  'מהם מקורות החלבון העיקריים שלי?',
  'מה כדאי לאכול עכשיו?',
  'תוסיף את אותה ארוחת בוקר כמו אתמול',
  'יש נתונים חסרים או חריגים?',
];

/// One-tap follow-ups that fit the previous answer.
List<String> followUps(Map<String, dynamic>? prev) {
  if (prev == null) return const [];
  final kind = prev['kind'], metric = prev['metric'], days = prev['days'];
  if (!const ['status', 'summary', 'goal_days', 'sources', 'suggest'].contains(kind)) return const [];
  return [
    if (kind == 'status') prev['offset'] == 1 ? 'והיום?' : 'ואתמול?',
    if (kind == 'status') 'ומה עם השבוע?',
    if (days != null) days == 30 ? 'ומה עם השבוע?' : 'ומה עם החודש?',
    for (final m in [Metric.protein, Metric.fiber, Metric.calories])
      if (m.name != metric && !(kind == 'suggest' && m == Metric.calories)) 'ומה עם ${m.label}?',
  ];
}

Future<void> openAgent(BuildContext context, [String? question]) =>
    hPush(context, HealthAgentScreen(question: question));

/// A short contextual insight that continues in the chat.
class InsightNote extends StatelessWidget {
  const InsightNote(this.text, this.question, {super.key});
  final String text, question;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        hint: 'פתיחת עוזר התזונה',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openAgent(context, question),
          child: HNotice(text,
              icon: Icons.lightbulb_outline, action: const Icon(Icons.chat_bubble_outline, size: 18, color: HealthColors.green)),
        ),
      );
}

class HealthAgentScreen extends ConsumerStatefulWidget {
  const HealthAgentScreen({super.key, this.question});
  final String? question;
  @override
  ConsumerState<HealthAgentScreen> createState() => _HealthAgentScreenState();
}

class _HealthAgentScreenState extends ConsumerState<HealthAgentScreen> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.question != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send(widget.question!);
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty || ref.read(healthChatProvider).busy) return;
    _text.clear();
    ref.read(healthChatProvider.notifier).send(text, healthError);
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(healthChatProvider);
    final open = {for (final d in ref.watch(healthOpenDraftsProvider).valueOrNull ?? const <MealDraft>[]) d.id};
    final lastFor = {for (final m in chat.messages) if (m.draft != null) m.draft!.id: m};
    final next = chat.busy || chat.messages.isEmpty || chat.messages.last.draft != null ? const <String>[] : followUps(chat.previous);
    final starters = HGap(gap: 8, children: [
      for (final s in _starters)
        HCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => _send(s),
          child: Row(children: [
            Expanded(child: Text(s, style: const TextStyle(fontWeight: FontWeight.w500))),
            const Icon(Icons.chevron_right, size: 20, color: HealthColors.green),
          ]),
        ),
    ]);

    final items = <Widget>[
      if (chat.messages.isEmpty)
        HGap(children: [
          const Align(alignment: AlignmentDirectional.centerStart, child: HIcon(Icons.forum_outlined)),
          const Text('במה אפשר לעזור?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const Text('אפשר לשאול על התזונה שלכם, לתעד ארוחה או לתקן ארוחה קודמת. התשובות מחושבות מהנתונים שתיעדתם, וכל שינוי ביומן מחכה לאישור שלכם.',
              style: TextStyle(height: 1.4)),
          starters,
          const Text('העוזר אינו נותן ייעוץ רפואי.', style: hMuted),
        ]),
      for (final m in chat.messages)
        Align(
          alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
          child: FractionallySizedBox(
            widthFactor: 0.88,
            alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
            child: Align(
              alignment: m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: m.mine ? HealthColors.green : AppColors.card,
                  border: m.mine ? null : Border.all(color: AppColors.line),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(m.text, style: TextStyle(color: m.mine ? Colors.white : AppColors.ink, height: 1.45)),
                  if (m.draft != null) ...[
                    const Divider(height: 20),
                    Text('${m.draft!.name} · ${healthOptionalKcal(draftTotal(m.draft!.items, Metric.calories))}', style: hBold),
                    for (final i in m.draft!.items) Text('${i.name} · ${healthAmount(i.amount, i.servingUnit)}', style: hMuted),
                    const SizedBox(height: 8),
                    if (!identical(lastFor[m.draft!.id], m))
                      const Text('עודכן בהמשך השיחה', style: hMuted)
                    else if (open.contains(m.draft!.id) || ref.watch(healthOpenDraftsProvider).isLoading)
                      FilledButton(
                        onPressed: () => reviewFrom(
                            context, ref, () => ref.read(healthActionsProvider).readDraft(m.draft!.id), fresh: false),
                        child: const Text('בדיקה ואישור'),
                      )
                    else
                      const Text('הטיוטה נסגרה', style: hMuted),
                  ],
                ]),
              ),
            ),
          ),
        ),
      if (chat.busy) const Align(alignment: AlignmentDirectional.centerEnd, child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('עוזר התזונה'), actions: [
        if (chat.messages.isNotEmpty && !chat.busy) ...[
          IconButton(
            tooltip: 'שאלות לדוגמה',
            icon: const Icon(Icons.help_outline),
            onPressed: () async {
              final q = await hSheet<String>(
                  context,
                  'שאלות לדוגמה',
                  (ctx) => HChips([for (final s in _starters) ActionChip(label: Text(s), onPressed: () => Navigator.pop(ctx, s))]));
              if (q != null && mounted) _send(q);
            },
          ),
          IconButton(tooltip: 'שיחה חדשה', onPressed: ref.read(healthChatProvider.notifier).clear, icon: const Icon(Icons.add_comment_outlined)),
        ],
      ]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(children: [
              Expanded(
                child: chat.messages.isEmpty
                    ? ListView(padding: const EdgeInsets.all(16), children: items)
                    : ListView.separated(
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => items[items.length - 1 - i],
                      ),
              ),
              if (next.isNotEmpty)
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: next.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => Center(
                      child: ActionChip(
                        backgroundColor: HealthColors.mint,
                        side: BorderSide.none,
                        label: Text(next[i], style: const TextStyle(color: HealthColors.green, fontWeight: FontWeight.w600)),
                        onPressed: () => _send(next[i]),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      key: const Key('health-chat-input'),
                      controller: _text,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: const InputDecoration(hintText: 'שאלו או כתבו מה אכלתם', contentPadding: EdgeInsets.all(14)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const Key('health-chat-send'),
                    tooltip: 'שליחה',
                    onPressed: chat.busy ? null : () => _send(_text.text),
                    icon: const Icon(Icons.send),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
