import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/catalog.dart';
import '../models/outfit.dart';
import '../models/shopping_item.dart';
import '../models/wardrobe_item.dart';
import '../services/providers.dart';
import '../services/try_on.dart';
import 'common.dart';

/// Shows an outfit with rating, save, swap, recolour and shopping-list actions.
///
/// [onChanged] receives every edit; the parent decides where to keep it.
class OutfitCard extends ConsumerWidget {
  const OutfitCard({super.key, required this.outfit, required this.onChanged, this.onDelete});
  final Outfit outfit;
  final ValueChanged<Outfit> onChanged;
  final VoidCallback? onDelete;

  static const _displayOrder = [
    OutfitSlot.outerwear,
    OutfitSlot.top,
    OutfitSlot.onePiece,
    OutfitSlot.bottom,
    OutfitSlot.shoes,
    OutfitSlot.bag,
    OutfitSlot.accessory,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wardrobe = ref.watch(wardrobeProvider);
    final byId = {for (final i in wardrobe) i.id: i};
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final slots = _displayOrder.where((s) => outfit.items.containsKey(s) && byId[outfit.items[s]] != null).toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(outfit.title, style: t.titleMedium)),
                IconButton(
                  tooltip: outfit.saved ? 'Saved' : 'Save outfit',
                  icon: Icon(outfit.saved ? Icons.bookmark : Icons.bookmark_border),
                  onPressed: () => onChanged(outfit.copyWith(saved: !outfit.saved)),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) => _menu(context, ref, v),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'worn', child: Text('I wore this today')),
                    const PopupMenuItem(value: 'add', child: Text('Add a piece')),
                    const PopupMenuItem(value: 'rename', child: Text('Rename')),
                    if (onDelete != null) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _LookPanel(outfit: outfit),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (slots.isEmpty && outfit.missing.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('No pieces from your wardrobe yet.', style: t.bodyMedium),
                    )
                  else
                    SizedBox(
                      height: 160,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: slots.length + outfit.missing.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          if (i >= slots.length) return _IdeaTile(piece: outfit.missing[i - slots.length]);
                          final slot = slots[i];
                          final item = byId[outfit.items[slot]]!;
                          return _SlotTile(slot: slot, item: item, onTap: () => _editSlot(context, ref, slot, item));
                        },
                      ),
                    ),
                  if (outfit.reason.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(outfit.reason, style: t.bodyMedium),
                  ],
                ]),
              ),
            ]),
            if (outfit.missing.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: Text(
                    slots.isEmpty ? 'Pieces for this look' : 'To complete this look',
                    style: t.labelLarge?.copyWith(color: scheme.primary),
                  ),
                ),
                if (outfit.missing.length > 1)
                  TextButton(onPressed: () => _addAllMissing(context, ref), child: const Text('Add all to list')),
              ]),
              for (final m in outfit.missing) _MissingRow(piece: m, onAdd: () => _addMissing(context, ref, m)),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                for (var star = 1; star <= 5; star++)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Rate $star',
                    icon: Icon((outfit.rating ?? 0) >= star ? Icons.star : Icons.star_border, color: Colors.amber),
                    onPressed: () => onChanged(outfit.copyWith(rating: star, saved: true)),
                  ),
                const Spacer(),
                if (outfit.wornDates.isNotEmpty)
                  Text('Worn ${outfit.wornDates.length}×', style: t.bodySmall),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String action) async {
    switch (action) {
      case 'worn':
        final now = DateTime.now();
        await ref.read(wardrobeProvider.notifier).markWorn(outfit.items.values, now);
        onChanged(outfit.copyWith(wornDates: [...outfit.wornDates, now], saved: true));
        if (context.mounted) showSnack(context, 'Logged as worn today');
      case 'add':
        final free = OutfitSlot.values.where((s) => !outfit.items.containsKey(s)).toList();
        final slot = await showModalBottomSheet<OutfitSlot>(
          context: context,
          builder: (_) => SafeArea(
            child: ListView(shrinkWrap: true, children: [
              for (final s in free) ListTile(title: Text(s.label), onTap: () => Navigator.pop(context, s)),
            ]),
          ),
        );
        if (slot != null && context.mounted) await _editSlot(context, ref, slot, null);
      case 'rename':
        final ctrl = TextEditingController(text: outfit.title);
        final name = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Outfit name'),
            content: TextField(controller: ctrl, autofocus: true),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Save')),
            ],
          ),
        );
        if (name != null && name.isNotEmpty) onChanged(outfit.copyWith(name: name));
      case 'delete':
        onDelete?.call();
    }
  }

  /// Swap, recolour or remove the piece in [slot].
  Future<void> _editSlot(BuildContext context, WidgetRef ref, OutfitSlot slot, WardrobeItem? current) async {
    final wardrobe = ref.read(wardrobeProvider);
    final history = ref.read(outfitsProvider);
    final options = ref
        .read(recommenderProvider)
        .alternatives(slot, outfit, wardrobe, outfit.context, history: history)
        .take(12)
        .toList();

    final result = await showModalBottomSheet<_SlotEdit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _SlotEditSheet(slot: slot, current: current, options: options),
    );
    if (result == null || !context.mounted) return;

    switch (result) {
      case _Swap(:final item):
        onChanged(outfit.copyWith(items: {...outfit.items, slot: item.id}, source: OutfitSource.manual));
      case _Remove():
        onChanged(outfit.copyWith(items: Map.of(outfit.items)..remove(slot), source: OutfitSource.manual));
      case _Recolour(:final colour):
        final category = current?.category ?? slot.categories.first;
        final match = wardrobe.where((i) =>
            i.isActive && i.id != current?.id && i.category == category && i.colours.contains(colour));
        if (match.isNotEmpty) {
          onChanged(outfit.copyWith(items: {...outfit.items, slot: match.first.id}, source: OutfitSource.manual));
          showSnack(context, 'Swapped in your ${match.first.name}');
        } else {
          final what = current == null ? slot.label.toLowerCase() : current.name.toLowerCase();
          await _addToList(
            context,
            ref,
            ShoppingItem(
              id: newId(),
              description: '${_capitalise(what)} in $colour',
              category: category,
              colour: colour,
              neededBy: outfit.context.date,
              outfitIds: [outfit.id],
            ),
          );
        }
    }
  }

  Future<void> _addMissing(BuildContext context, WidgetRef ref, MissingPiece m) => _addToList(
        context,
        ref,
        ShoppingItem(
          id: newId(),
          description: m.description,
          category: m.slot.categories.first,
          colour: m.colour,
          neededBy: outfit.context.date,
          outfitIds: [outfit.id],
        ),
      );

  Future<void> _addAllMissing(BuildContext context, WidgetRef ref) async {
    final list = ref.read(shoppingProvider.notifier);
    var added = 0;
    for (final m in outfit.missing) {
      if (list.hasOpen(m.description)) continue;
      await list.save(ShoppingItem(
        id: newId(),
        description: m.description,
        category: m.slot.categories.first,
        colour: m.colour,
        neededBy: outfit.context.date,
        outfitIds: [outfit.id],
      ));
      added++;
    }
    if (added > 0 && !outfit.saved) onChanged(outfit.copyWith(saved: true));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added == 0 ? 'Already on your shopping list' : 'Added $added pieces to your shopping list'),
        action: SnackBarAction(label: 'View', onPressed: () => context.go('/shop')),
      ));
    }
  }

  Future<void> _addToList(BuildContext context, WidgetRef ref, ShoppingItem item) async {
    final list = ref.read(shoppingProvider.notifier);
    if (list.hasOpen(item.description)) {
      showSnack(context, 'Already on your shopping list');
      return;
    }
    await list.save(item);
    // Keep the outfit so the list entry can link back to it.
    if (!outfit.saved) onChanged(outfit.copyWith(saved: true));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Added "${item.description}" to your shopping list'),
        action: SnackBarAction(label: 'View', onPressed: () => context.go('/shop')),
      ));
    }
  }

  static String _capitalise(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// The outfit on the user: the picture if one was made, otherwise a big
/// "See it on you" button that opens Show on me and starts the picture.
class _LookPanel extends ConsumerWidget {
  const _LookPanel({required this.outfit});
  final Outfit outfit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final ready = profile.readyForTryOn && ref.watch(aiProvider).canTryOn;
    final picture = ref.watch(tryOnServiceProvider).latestFront(outfit, profile);
    const w = 124.0, h = 186.0;

    final Widget child;
    if (picture != null) {
      child = Stack(fit: StackFit.expand, children: [
        Image.memory(picture, fit: BoxFit.cover, gaplessPlayback: true),
        Positioned(
          left: 6,
          bottom: 6,
          child: Chip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.threesixty, size: 16),
            label: const Text('On you'),
          ),
        ),
      ]);
    } else {
      child = Padding(
        padding: const EdgeInsets.all(10),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.accessibility_new, size: 44, color: scheme.onPrimaryContainer),
          const SizedBox(height: 8),
          Text('See it on you',
              textAlign: TextAlign.center, style: t.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
          const SizedBox(height: 4),
          Text(ready ? 'Tap to make the picture' : 'Set up your profile first',
              textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: scheme.onPrimaryContainer)),
        ]),
      );
    }
    return Semantics(
      button: true,
      label: picture != null ? 'Show on me: open the picture of you in this outfit' : 'Show on me: see it on you',
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(picture == null && ready ? '/try-on?make=1' : '/try-on', extra: outfit),
          child: SizedBox(width: w, height: h, child: ExcludeSemantics(child: child)),
        ),
      ),
    );
  }
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.slot, required this.item, required this.onTap});
  final OutfitSlot slot;
  final WardrobeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 100,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ItemPhoto.forItem(item, size: 100),
            const SizedBox(height: 4),
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            Text(slot.label, style: t.labelSmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
          ],
        ),
      ),
    );
  }
}

/// A piece to buy, shown next to owned pieces: its colour and name.
class _IdeaTile extends StatelessWidget {
  const _IdeaTile({required this.piece});
  final MissingPiece piece;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final colour = piece.colour == null ? null : colourByName(piece.colour!)?.color;
    return SizedBox(
      width: 100,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            color: colour ?? scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant),
          ),
          alignment: Alignment.bottomRight,
          padding: const EdgeInsets.all(6),
          child: CircleAvatar(
            radius: 14,
            backgroundColor: scheme.surface,
            child: Icon(Icons.shopping_bag_outlined, size: 16, color: scheme.primary),
          ),
        ),
        const SizedBox(height: 4),
        Text(piece.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        Text('To buy · ${piece.slot.label}', style: t.labelSmall?.copyWith(color: scheme.primary)),
      ]),
    );
  }
}

class _MissingRow extends StatelessWidget {
  const _MissingRow({required this.piece, required this.onAdd});
  final MissingPiece piece;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: piece.colour != null && colourByName(piece.colour!) != null
            ? ColourDot(piece.colour!, size: 20)
            : const Icon(Icons.add_shopping_cart),
        title: Text(piece.description),
        subtitle: Text(piece.slot.label),
        trailing: TextButton(onPressed: onAdd, child: const Text('Add to list')),
      );
}

sealed class _SlotEdit {}

class _Swap extends _SlotEdit {
  _Swap(this.item);
  final WardrobeItem item;
}

class _Remove extends _SlotEdit {}

class _Recolour extends _SlotEdit {
  _Recolour(this.colour);
  final String colour;
}

class _SlotEditSheet extends StatelessWidget {
  const _SlotEditSheet({required this.slot, required this.current, required this.options});
  final OutfitSlot slot;
  final WardrobeItem? current;
  final List<WardrobeItem> options;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(current == null ? 'Add ${slot.label.toLowerCase()}' : 'Change ${slot.label.toLowerCase()}',
                style: t.titleMedium),
            const SizedBox(height: 12),
            Text('From your wardrobe', style: t.labelLarge),
            const SizedBox(height: 8),
            if (options.isEmpty)
              Text('Nothing else in your wardrobe fits this slot.', style: t.bodyMedium)
            else
              SizedBox(
                height: 130,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: options.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => InkWell(
                    onTap: () => Navigator.pop(context, _Swap(options[i])),
                    child: SizedBox(
                      width: 90,
                      child: Column(children: [
                        ItemPhoto.forItem(options[i], size: 90),
                        const SizedBox(height: 4),
                        Text(options[i].name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                      ]),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text('Same piece in another colour', style: t.labelLarge),
            const SizedBox(height: 4),
            Text('Uses one from your wardrobe if you have it, otherwise adds it to your shopping list.',
                style: t.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in kColours)
                  if (!(current?.colours.contains(c.name) ?? false))
                    ActionChip(
                      avatar: ColourDot(c.name),
                      label: Text(c.name),
                      onPressed: () => Navigator.pop(context, _Recolour(c.name)),
                    ),
              ],
            ),
            if (current != null) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () => Navigator.pop(context, _Remove()),
                icon: const Icon(Icons.remove_circle_outline),
                label: Text('Remove ${slot.label.toLowerCase()} from outfit'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
