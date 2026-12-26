import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/supabase/supabase_providers.dart';
import '../../../../core/theme/app_theme.dart';

class HealthSignInScreen extends ConsumerStatefulWidget {
  const HealthSignInScreen({super.key, this.popOnSuccess = true});

  final bool popOnSuccess;

  @override
  ConsumerState<HealthSignInScreen> createState() => _HealthSignInScreenState();
}

class _HealthSignInScreenState extends ConsumerState<HealthSignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(supabaseClientProvider).auth.signInWithPassword(
            email: _email.text.trim(),
            password: _password.text,
          );
      if (!mounted) return;
      if (widget.popOnSuccess) Navigator.of(context).pop(true);
    } on AuthException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = 'ההתחברות נכשלה');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('התחברות לבריאות')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'התחברות חד־פעמית. החיבור נשמר במכשיר.',
          ),
          const SizedBox(height: 16),
          Semantics(
            identifier: 'health-sign-in-email',
            textField: true,
            child: TextField(
              key: const Key('health-sign-in-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'אימייל'),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            identifier: 'health-sign-in-password',
            textField: true,
            child: TextField(
              key: const Key('health-sign-in-password'),
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'סיסמה'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 20),
          Semantics(
            identifier: 'health-sign-in-submit',
            button: true,
            child: FilledButton(
              key: const Key('health-sign-in-submit'),
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'מתחבר...' : 'התחבר'),
            ),
          ),
        ],
      ),
    );
  }
}
