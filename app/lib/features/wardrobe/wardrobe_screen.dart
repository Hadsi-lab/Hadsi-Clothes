import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/wardrobe_item.dart';
import '../../widgets/common.dart';

class WardrobeScreen extends ConsumerStatefulWidget {
  const WardrobeScreen({super.key});

  @override
  ConsumerState<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends ConsumerState<WardrobeScreen> {
  ItemCategory? _category;
  String? _colour;
  bool _showInactive = false;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(wardrobeProvider);
    final items = all
        .where((i) => _category == null || i.category == _category)
        .where((i) => _colour == null || i.colours.contains(_colour))
        .where((i) => _showInactive || i.isActive)
        .toList();
    final usedColours = {for (final i in all) ...i.colours}.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Wardrobe'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.palette_outlined),
            tooltip: 'Filter by colour',
            onSelected: (c) => setState(() => _colour = c.isEmpty ? null : c),
            itemBuilder: (_) => [
              const PopupMenuItem(value: '', child: Text('All colours')),
              for (final c in usedColours)
                PopupMenuItem(value: c, child: Row(children: [ColourDot(c), const SizedBox(width: 8), Text(c)])),
            ],
          ),
          IconButton(
            tooltip: _showInactive ? 'Hide repair/outgrown/donated' : 'Show repair/outgrown/donated',
            icon: Icon(_showInactive ? Icons.visibility : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _showInactive = !_showInactive),
          ),
        ],
      ),
      floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        FloatingActionButton.extended(
          heroTag: 'add-from-link',
          onPressed: () => context.go('/wardrobe/import'),
          icon: const Icon(Icons.link),
          label: const Text('From a shop link'),
        ),
        const SizedBox(height: 12),
        FloatingActionButton.extended(
          heroTag: 'add-item',
          onPressed: () => context.go('/wardrobe/add'),
          icon: const Icon(Icons.add_a_photo),
          label: const Text('Add item'),
        ),
      ]),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('All (${all.length})'),
                    selected: _category == null,
                    onSelected: (_) => setState(() => _category = null),
                  ),
                ),
                for (final c in ItemCategory.values)
                  if (all.any((i) => i.category == c))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('${c.label} (${all.where((i) => i.category == c).length})'),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? EmptyState(
                    icon: Icons.checkroom,
                    title: all.isEmpty ? 'Your wardrobe is empty' : 'Nothing matches these filters',
                    message: all.isEmpty ? 'Add clothes, shoes and accessories with a few photos each.' : null,
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 200,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _ItemTile(item: items[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item});
  final WardrobeItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.go('/wardrobe/item/${item.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ItemPhoto.forItem(item),
                if (item.favourite)
                  const Positioned(top: 6, right: 6, child: Icon(Icons.favorite, color: Colors.redAccent, size: 18)),
                if (!item.isActive)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Chip(label: Text(item.status.name), visualDensity: VisualDensity.compact),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
          Row(children: [
            for (final c in item.colours.take(4))
              Padding(padding: const EdgeInsets.only(right: 4), child: ColourDot(c, size: 12)),
          ]),
        ],
      ),
    );
  }
}
