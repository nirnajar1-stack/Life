import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../domain/providers/health_providers.dart';
import '../health_format.dart';
import '../widgets/health_auth_gate.dart';
import '../widgets/health_ui.dart';

class HealthTelegramScreen extends ConsumerStatefulWidget {
  const HealthTelegramScreen({super.key});

  @override
  ConsumerState<HealthTelegramScreen> createState() =>
      _HealthTelegramScreenState();
}

class _HealthTelegramScreenState extends ConsumerState<HealthTelegramScreen> {
  String? _code;
  String? _expiresAt;
  String? _error;
  var _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _error = 'הפעולה נכשלה');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(healthTelegramStatusProvider);
    return HealthAuthGate(
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(title: const Text('Telegram')),
        body: status.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => AppErrorState(
            title: 'לא ניתן לטעון את החיבור',
            error: healthError(error),
            onRetry: () => ref.invalidate(healthTelegramStatusProvider),
          ),
          data: (data) {
            final linked = data?['linked'] == true;
            final enabled = data?['enabled'] == true;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: HCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const HIcon(Icons.send_outlined),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Life Health', style: hTitle)),
                    linked && enabled
                        ? const HTag('מחובר', fg: HealthColors.green, bg: HealthColors.mint)
                        : HTag(linked ? 'כבוי' : 'לא מחובר'),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    linked
                        ? (enabled
                            ? 'החשבון מקושר לבוט. אפשר לאשר טיוטה ב-Telegram או באפליקציה, והיא תישמר פעם אחת בלבד.'
                            : 'החשבון מקושר, והאינטגרציה כבויה.')
                        : 'צרו קוד חד־פעמי ושלחו אותו לבוט Life Health. הקוד תקף ל־10 דקות.',
                  ),
                  if (_code != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      identifier: 'health-telegram-code',
                      child: SelectableText(
                        _code!,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    if (_expiresAt != null)
                      Text('בתוקף עד ${_formatExpiry(_expiresAt!)}'),
                    TextButton(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: _code!)),
                      child: const Text('העתקת הקוד'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  ],
                  const SizedBox(height: 16),
                  Semantics(
                    identifier: 'health-telegram-create-code',
                    button: true,
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                final created = await ref
                                    .read(healthActionsProvider)
                                    .createTelegramLinkCode();
                                setState(() {
                                  _code = created['code']?.toString();
                                  _expiresAt =
                                      created['expires_at']?.toString();
                                });
                              }),
                      child: Text(linked ? 'קוד לקישור מחדש' : 'יצירת קוד קישור'),
                    ),
                  ),
                  if (linked) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      identifier: 'health-telegram-enabled',
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('האינטגרציה פעילה'),
                        value: enabled,
                        onChanged: _busy
                            ? null
                            : (value) => _run(() => ref
                                .read(healthActionsProvider)
                                .setTelegramEnabled(value)),
                      ),
                    ),
                    Semantics(
                      identifier: 'health-telegram-unlink',
                      button: true,
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (!await hConfirm(context, 'לנתק את Telegram?', 'ארוחות שכבר תועדו יישמרו.', 'ניתוק')) return;
                                await _run(() async {
                                  await ref
                                      .read(healthActionsProvider)
                                      .unlinkTelegram();
                                  setState(() {
                                    _code = null;
                                    _expiresAt = null;
                                  });
                                });
                              },
                        child: const Text('ניתוק Telegram'),
                      ),
                    ),
                  ],
                ],
              ),
              ))),
            );
          },
        ),
      ),
    );
  }

  String _formatExpiry(String raw) {
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return raw;
    final hour = parsed.hour.toString().padLeft(2, '0');
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day}.${parsed.month}.${parsed.year} $hour:$minute';
  }
}
