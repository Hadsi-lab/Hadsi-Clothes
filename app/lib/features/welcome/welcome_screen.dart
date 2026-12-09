import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../services/ideas/idea_catalogue.dart';
import '../../services/onboarding.dart';

/// Shown once after signing in: set up your profile first, or later.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    Future<void> done({required bool setUp}) async {
      await ref.read(onboardingProvider.notifier).markWelcomed();
      if (!context.mounted) return;
      context.go('/today');
      if (setUp) context.push('/profile');
    }

    Widget step(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(backgroundColor: scheme.primaryContainer, child: Icon(icon, color: scheme.onPrimaryContainer)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleMedium),
                Text(text, style: t.bodyMedium),
              ]),
            ),
          ]),
        );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
              Icon(Icons.accessibility_new, size: 56, color: scheme.primary),
              const SizedBox(height: 16),
              Text('See every outfit on you', style: t.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                'Start with your profile so Wearwise can show outfits on you, not on a model.',
                style: t.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              step(Icons.face_retouching_natural, 'Add a few photos of yourself',
                  'One of your face and one full-length. Saved in your own cloud storage.'),
              step(Icons.straighten, 'Tell us your size and shape',
                  'Optional: height, weight and body shape for truer pictures and better suggestions.'),
              step(Icons.auto_awesome, 'See outfits on you',
                  'From your wardrobe, mixed with new pieces, or complete looks to shop.'),
              const SizedBox(height: 8),
              Text('Suggest clothes from', style: t.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<StyleAudience>(
                segments: [
                  for (final a in [StyleAudience.menswear, StyleAudience.womenswear, StyleAudience.any])
                    ButtonSegment(value: a, label: Text(a.label)),
                ],
                selected: {ref.watch(profileProvider).style},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  final n = ref.read(profileProvider.notifier);
                  n.save(ref.read(profileProvider).copyWith(style: s.first));
                },
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Set up my profile'),
                onPressed: () => done(setUp: true),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => done(setUp: false), child: const Text('Later')),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A reminder on the home screen until the profile is ready for Show on me.
class ProfileReminder extends ConsumerWidget {
  const ProfileReminder({super.key, required this.ready});
  final bool ready;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ready || ref.watch(onboardingProvider).reminderHidden) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Card(
      color: scheme.primaryContainer,
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(children: [
          Icon(Icons.accessibility_new, color: scheme.onPrimaryContainer, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('See outfits on you', style: t.titleMedium?.copyWith(color: scheme.onPrimaryContainer)),
              Text('Set up your profile with a couple of photos.',
                  style: t.bodyMedium?.copyWith(color: scheme.onPrimaryContainer)),
            ]),
          ),
          FilledButton(onPressed: () => context.push('/profile'), child: const Text('Set up')),
          IconButton(
            tooltip: 'Hide',
            icon: const Icon(Icons.close),
            onPressed: () => ref.read(onboardingProvider.notifier).hideReminder(),
          ),
        ]),
      ),
    );
  }
}
