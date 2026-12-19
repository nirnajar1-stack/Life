import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase/supabase_providers.dart';

final authSessionProvider = StreamProvider<Session?>((ref) async* {
  final client = ref.watch(supabaseClientProvider);
  yield client.auth.currentSession;
  yield* client.auth.onAuthStateChange.map((event) => event.session);
});

final currentAuthSessionProvider = Provider<Session?>((ref) {
  final asyncSession = ref.watch(authSessionProvider);
  return asyncSession.valueOrNull ??
      ref.watch(supabaseClientProvider).auth.currentSession;
});
