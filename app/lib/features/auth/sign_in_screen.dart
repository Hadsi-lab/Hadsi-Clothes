import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/auth/auth_service.dart';
import '../../widgets/common.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  AuthProvider? _busy;

  Future<void> _run(AuthProvider which, Future<void> Function() action) async {
    setState(() => _busy = which);
    try {
      await action();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final auth = ref.read(authProvider.notifier);
    final busy = _busy != null;

    Widget spinnerOr(AuthProvider p, Widget icon) =>
        _busy == p ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : icon;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.checkroom, size: 72, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 16),
                    Text('Wearwise', style: t.displaySmall, textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    Text('Outfits from the clothes you own.', style: t.bodyLarge, textAlign: TextAlign.center),
                    const SizedBox(height: 40),
                    FilledButton.icon(
                      onPressed: busy ? null : () => _run(AuthProvider.google, auth.signInWithGoogle),
                      icon: spinnerOr(AuthProvider.google, const Icon(Icons.g_mobiledata)),
                      label: const Text('Continue with Google'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : () => _run(AuthProvider.microsoft, auth.signInWithMicrosoft),
                      icon: spinnerOr(AuthProvider.microsoft, const Icon(Icons.window)),
                      label: const Text('Continue with Microsoft'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: busy ? null : () => _run(AuthProvider.guest, auth.continueAsGuest),
                      child: const Text('Continue without an account'),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Your photos and wardrobe are saved in a private Wearwise folder in your own '
                      'Google Drive or OneDrive, and sync across your devices. '
                      'Without an account they stay on this device.',
                      style: t.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
