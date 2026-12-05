import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/outfit.dart';
import '../../models/outfit_context.dart';
import '../../widgets/common.dart';
import '../../widgets/outfit_card.dart';

class OutfitsScreen extends ConsumerStatefulWidget {
  const OutfitsScreen({super.key});

  @override
  ConsumerState<OutfitsScreen> createState() => _OutfitsScreenState();
}

class _OutfitsScreenState extends ConsumerState<OutfitsScreen> {
  EventType? _event;

  Future<void> _newOutfit() async {
    final o = Outfit(id: newId(), items: const {}, source: OutfitSource.manual, saved: true, name: 'My outfit');
    await ref.read(outfitsProvider.notifier).save(o);
    if (mounted) context.go('/outfits/${o.id}');
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(outfitsProvider).where((o) => o.saved).toList();
    final outfits = all.where((o) => _event == null || o.context.event == _event).toList()
      ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    final events = {for (final o in all) o.context.event};

    return Scaffold(
      appBar: AppBar(title: const Text('Saved outfits')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newOutfit,
        icon: const Icon(Icons.add),
        label: const Text('Build from scratch'),
      ),
      body: Column(children: [
        if (events.length > 1)
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All'),
                    selected: _event == null,
                    onSelected: (_) => setState(() => _event = null),
                  ),
                ),
                for (final e in events)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(e.label),
                      selected: _event == e,
                      onSelected: (_) => setState(() => _event = e),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: outfits.isEmpty
              ? const EmptyState(
                  icon: Icons.bookmark_border,
                  title: 'No saved outfits yet',
                  message: 'Save or rate a suggestion, or build one from scratch.',
                )
              : PageBody(
                  maxWidth: 800,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: outfits.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => _SavedOutfit(outfit: outfits[i]),
                  ),
                ),
        ),
      ]),
    );
  }
}

class _SavedOutfit extends ConsumerWidget {
  const _SavedOutfit({required this.outfit});
  final Outfit outfit;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutfitCard(
        outfit: outfit,
        onChanged: (o) => ref.read(outfitsProvider.notifier).save(o),
        onDelete: () => ref.read(outfitsProvider.notifier).remove(outfit.id),
      );
}

class OutfitDetailScreen extends ConsumerWidget {
  const OutfitDetailScreen({super.key, required this.outfitId});
  final String outfitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(outfitsProvider);
    final outfit = ref.read(outfitsProvider.notifier).byId(outfitId);
    return Scaffold(
      appBar: AppBar(title: Text(outfit?.title ?? 'Outfit')),
      body: outfit == null
          ? const EmptyState(icon: Icons.search_off, title: 'Outfit not found')
          : PageBody(
              maxWidth: 800,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                OutfitCard(
                  outfit: outfit,
                  onChanged: (o) => ref.read(outfitsProvider.notifier).save(o),
                  onDelete: () async {
                    await ref.read(outfitsProvider.notifier).remove(outfit.id);
                    if (context.mounted) context.go('/outfits');
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Tap a piece to swap it or try another colour. Use the menu to add a piece.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
            ),
    );
  }
}
