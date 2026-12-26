import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/layout/app_layout.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../domain/providers/health_providers.dart';
import '../widgets/health_auth_gate.dart';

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
            error: error,
            onRetry: () => ref.invalidate(healthTelegramStatusProvider),
          ),
          data: (data) {
            final linked = data?['linked'] == true;
            final enabled = data?['enabled'] == true;
            return AppLayout.constrain(
              context: context,
              child: ListView(
                padding: AppLayout.pagePadding,
                children: [
                  const Text(
                    'Life Health',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    linked
                        ? (enabled
                            ? 'החשבון מקושר לבוט. ארוחה נשמרת רק אחרי אישור בטלגרם.'
                            : 'החשבון מקושר, והאינטגרציה כבויה.')
                        : 'צור קוד חד־פעמי ושלח אותו לבוט Life Health. הקוד תקף ל־10 דקות.',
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
                      child: const Text('העתק קוד'),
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
                      child: Text(linked ? 'קוד לקישור מחדש' : 'צור קוד קישור'),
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
                            : () => _run(() async {
                                  await ref
                                      .read(healthActionsProvider)
                                      .unlinkTelegram();
                                  setState(() {
                                    _code = null;
                                    _expiresAt = null;
                                  });
                                }),
                        child: const Text('נתק את Telegram'),
                      ),
                    ),
                  ],
                ],
              ),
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
