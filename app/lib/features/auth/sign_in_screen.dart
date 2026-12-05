import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/auth/auth_service.dart';
import '../../widgets/common.dart';

class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final auth = ref.read(authProvider.notifier);

    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } on SignInNotConfigured catch (e) {
        if (context.mounted) showSnack(context, e.toString());
      }
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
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
                    onPressed: () => run(auth.signInWithGoogle),
                    icon: const Icon(Icons.g_mobiledata),
                    label: const Text('Continue with Google'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () => run(auth.signInWithMicrosoft),
                    icon: const Icon(Icons.window),
                    label: const Text('Continue with Microsoft'),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => run(auth.continueAsGuest),
                    child: const Text('Continue without an account'),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Your photos and wardrobe are stored in your own Google Drive or OneDrive. '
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
    );
  }
}
