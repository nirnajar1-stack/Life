import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/auth_providers.dart';
import '../screens/health_sign_in_screen.dart';

class HealthAuthGate extends ConsumerWidget {
  const HealthAuthGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(currentAuthSessionProvider);
    if (session == null) {
      return const HealthSignInScreen(popOnSuccess: false);
    }
    return child;
  }
}
