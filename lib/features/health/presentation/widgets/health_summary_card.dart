import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/auth_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../screens/health_sign_in_screen.dart';

class HealthSummaryCard extends ConsumerWidget {
  const HealthSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(currentAuthSessionProvider);
    final signedIn = session != null;

    return SoftCard(
      onTap: signedIn
          ? null
          : () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => const HealthSignInScreen()),
              );
            },
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'בריאות',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          const SizedBox(height: 8),
          Semantics(
            identifier: signedIn
                ? 'health-session-signed-in'
                : 'health-session-signed-out',
            child: Text(
              signedIn ? 'מחובר' : 'התחברות חד־פעמית',
              key: Key(
                signedIn
                    ? 'health-session-signed-in'
                    : 'health-session-signed-out',
              ),
            ),
          ),
          if (signedIn)
            Semantics(
              identifier: 'health-session-email',
              child: Text(
                session.user.email ?? '',
                key: const Key('health-session-email'),
              ),
            ),
        ],
      ),
    );
  }
}
