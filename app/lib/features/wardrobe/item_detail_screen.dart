import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/outfit.dart';
import '../../widgets/common.dart';

class ItemDetailScreen extends ConsumerWidget {
  const ItemDetailScreen({super.key, required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(wardrobeProvider);
    final item = ref.read(wardrobeProvider.notifier).byId(itemId);
    if (item == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.search_off, title: 'Item not found'));
    }
    final inOutfits = ref.watch(outfitsProvider).where((o) => o.saved && o.items.values.contains(item.id)).toList();
    final t = Theme.of(context).textTheme;
    final date = DateFormat.yMMMd();

    return Scaffold(
      appBar: AppBar(
        title: Text(item.name),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/wardrobe/item/${item.id}/edit'),
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('Delete ${item.name}?'),
                  content: const Text('Its photos are deleted too.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok == true) {
                await ref.read(wardrobeProvider.notifier).remove(item.id);
                if (context.mounted) context.go('/wardrobe');
              }
            },
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SizedBox(
              height: 320,
              child: item.photoIds.isEmpty
                  ? ItemPhoto.forItem(item)
                  : PageView(children: [for (final p in item.photoIds) ItemPhoto(photoId: p, fit: BoxFit.contain)]),
            ),
            if (item.photoIds.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${item.photoIds.length} photos, swipe to see more',
                    style: t.bodySmall, textAlign: TextAlign.center),
              ),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(label: Text(item.category.label)),
              for (final c in item.colours) Chip(avatar: ColourDot(c), label: Text(c)),
              if (item.pattern.name != 'plain') Chip(label: Text(item.pattern.name)),
              Chip(label: Text('Formality ${item.formality}/5')),
              Chip(label: Text('Warmth ${item.warmth}/5')),
              if (item.waterproof) const Chip(label: Text('Waterproof')),
              if (item.activewear) const Chip(label: Text('Activewear')),
              for (final s in item.seasons) Chip(label: Text(s.name)),
            ]),
            const SizedBox(height: 16),
            if (item.brand != null) ListTile(title: const Text('Brand'), trailing: Text(item.brand!)),
            if (item.size != null) ListTile(title: const Text('Size'), trailing: Text(item.size!)),
            if (item.material != null) ListTile(title: const Text('Material'), trailing: Text(item.material!)),
            ListTile(title: const Text('Times worn'), trailing: Text('${item.wornDates.length}')),
            ListTile(
              title: const Text('Last worn'),
              trailing: Text(item.lastWorn == null ? 'Never' : date.format(item.lastWorn!)),
            ),
            ListTile(title: const Text('Added'), trailing: Text(date.format(item.createdAt))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                onPressed: () => context.go('/create?with=${item.id}'),
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Outfits with this'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final q = [if (item.colours.isNotEmpty) item.colours.first, item.category.label].join(' ');
                  context.go('/shop?tab=nearby&q=${Uri.encodeQueryComponent(q)}');
                },
                icon: const Icon(Icons.storefront),
                label: const Text('Find similar in stores'),
              ),
            ]),
            if (inOutfits.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('In ${inOutfits.length} saved outfit${inOutfits.length == 1 ? '' : 's'}', style: t.titleSmall),
              for (final Outfit o in inOutfits)
                ListTile(
                  leading: const Icon(Icons.bookmark_outline),
                  title: Text(o.title),
                  onTap: () => context.go('/outfits/${o.id}'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
