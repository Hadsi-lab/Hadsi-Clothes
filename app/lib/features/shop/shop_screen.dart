import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/shopping_item.dart';
import '../../services/providers.dart';
import '../../services/shop/store_directory.dart';
import '../../services/shop/wardrobe_match.dart';
import '../../widgets/common.dart';

class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key, this.initialTab = 0, this.initialQuery});
  final int initialTab;
  final String? initialQuery;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Shop'),
            bottom: const TabBar(tabs: [
              Tab(icon: Icon(Icons.checklist), text: 'Shopping list'),
              Tab(icon: Icon(Icons.near_me_outlined), text: 'Nearby'),
            ]),
          ),
          body: TabBarView(children: [const ShoppingListView(), NearbySearchView(initialQuery: initialQuery)]),
        ),
      );
}

// ------------------------------------------------------------------ list

class ShoppingListView extends ConsumerWidget {
  const ShoppingListView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(shoppingProvider);
    final toBuy = items.where((i) => i.status == ShoppingStatus.toBuy).toList();
    final done = items.where((i) => i.status != ShoppingStatus.toBuy).toList();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-to-list',
        onPressed: () => _editEntry(context, ref, null),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: items.isEmpty
          ? const EmptyState(
              icon: Icons.checklist,
              title: 'Your shopping list is empty',
              message: 'Add pieces from outfit suggestions, store searches, or by hand.',
            )
          : PageBody(
              maxWidth: 800,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
                children: [
                  for (final i in toBuy) _EntryTile(item: i),
                  if (done.isNotEmpty)
                    ExpansionTile(
                      title: Text('Done (${done.length})'),
                      children: [for (final i in done) _EntryTile(item: i)],
                    ),
                ],
              ),
            ),
    );
  }
}

class _EntryTile extends ConsumerWidget {
  const _EntryTile({required this.item});
  final ShoppingItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = DateFormat('d MMM');
    final details = [
      if (item.product != null)
        '${item.product!.storeName}${item.product!.price == null ? '' : ' · \$${item.product!.price!.toStringAsFixed(2)}'}',
      if (item.colour != null) item.colour!,
      if (item.size != null) 'size ${item.size}',
      if (item.budgetMax != null) 'under \$${item.budgetMax!.round()}',
      if (item.neededBy != null) 'by ${date.format(item.neededBy!)}',
      if (item.outfitIds.isNotEmpty) 'for ${item.outfitIds.length} outfit${item.outfitIds.length == 1 ? '' : 's'}',
    ];
    final done = item.status != ShoppingStatus.toBuy;

    return ListTile(
      leading: Checkbox(
        value: item.status == ShoppingStatus.bought,
        onChanged: (v) => _toggleBought(context, ref, v ?? false),
      ),
      title: Text(
        item.description,
        style: done ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
      ),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: item.priority == 1 && !done ? const Icon(Icons.priority_high, color: Colors.orange) : null,
      onTap: () => _editEntry(context, ref, item),
    );
  }

  Future<void> _toggleBought(BuildContext context, WidgetRef ref, bool bought) async {
    await ref
        .read(shoppingProvider.notifier)
        .save(item.copyWith(status: bought ? ShoppingStatus.bought : ShoppingStatus.toBuy));
    if (!bought || !context.mounted) return;
    final add = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Bought it'),
        content: Text('Add "${item.product?.productName ?? item.description}" to your wardrobe?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add to wardrobe')),
        ],
      ),
    );
    if (add == true && context.mounted) {
      final q = {
        'name': item.product?.productName ?? item.description,
        if (item.category != null) 'category': item.category!.name,
        if (item.colour != null) 'colour': item.colour!.split(' or ').first,
      };
      context.go(Uri(path: '/wardrobe/add', queryParameters: q).toString());
    }
  }
}

Future<void> _editEntry(BuildContext context, WidgetRef ref, ShoppingItem? existing) async {
  final result = await showModalBottomSheet<ShoppingItem>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _EntrySheet(existing: existing),
  );
  if (result != null) await ref.read(shoppingProvider.notifier).save(result);
}

class _EntrySheet extends ConsumerStatefulWidget {
  const _EntrySheet({this.existing});
  final ShoppingItem? existing;

  @override
  ConsumerState<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends ConsumerState<_EntrySheet> {
  late final _desc = TextEditingController(text: widget.existing?.description);
  late final _size = TextEditingController(text: widget.existing?.size);
  late final _budget = TextEditingController(text: widget.existing?.budgetMax?.round().toString());
  late ItemCategory? _category = widget.existing?.category;
  late String? _colour = widget.existing?.colour;
  late int _priority = widget.existing?.priority ?? 2;
  late DateTime? _neededBy = widget.existing?.neededBy;

  @override
  void dispose() {
    _desc.dispose();
    _size.dispose();
    _budget.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.existing;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(e == null ? 'Add to shopping list' : 'Edit entry', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _desc,
              autofocus: e == null,
              decoration: const InputDecoration(labelText: 'What do you need?', hintText: 'Tan leather belt'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<ItemCategory?>(
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Any')),
                    for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label)),
                  ],
                  onChanged: (v) => setState(() => _category = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: kColours.any((c) => c.name == _colour) ? _colour : null,
                  decoration: const InputDecoration(labelText: 'Colour'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Any')),
                    for (final c in kColours) DropdownMenuItem(value: c.name, child: Text(c.name)),
                  ],
                  onChanged: (v) => setState(() => _colour = v),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: _size, decoration: const InputDecoration(labelText: 'Size'))),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _budget,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Budget (A\$)', prefixText: '\$'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('High')),
                ButtonSegment(value: 2, label: Text('Normal')),
                ButtonSegment(value: 3, label: Text('Low')),
              ],
              selected: {_priority},
              onSelectionChanged: (s) => setState(() => _priority = s.first),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text(_neededBy == null ? 'Needed by: any time' : 'Needed by ${DateFormat.yMMMd().format(_neededBy!)}'),
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  firstDate: now.subtract(const Duration(days: 1)),
                  lastDate: now.add(const Duration(days: 365)),
                  initialDate: _neededBy ?? now,
                );
                setState(() => _neededBy = d);
              },
            ),
            if (e != null && e.outfitIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.checkroom),
                label: const Text('See the outfit this is for'),
                onPressed: () {
                  Navigator.pop(context);
                  context.go('/outfits/${e.outfitIds.first}');
                },
              ),
            ],
            const SizedBox(height: 16),
            Row(children: [
              if (e != null) ...[
                TextButton(
                  onPressed: () {
                    ref.read(shoppingProvider.notifier).remove(e.id);
                    Navigator.pop(context);
                  },
                  child: const Text('Delete'),
                ),
                if (e.status == ShoppingStatus.toBuy)
                  TextButton(
                    onPressed: () => Navigator.pop(context, e.copyWith(status: ShoppingStatus.dropped)),
                    child: const Text('Don\'t need'),
                  ),
              ],
              const Spacer(),
              FilledButton(
                onPressed: () {
                  final desc = _desc.text.trim();
                  if (desc.isEmpty) return;
                  final budget = double.tryParse(_budget.text.trim());
                  final size = _size.text.trim().isEmpty ? null : _size.text.trim();
                  final base = e ?? ShoppingItem(id: newId(), description: desc);
                  Navigator.pop(
                    context,
                    ShoppingItem(
                      id: base.id,
                      kind: base.kind,
                      description: desc,
                      category: _category,
                      colour: _colour,
                      size: size,
                      budgetMax: budget,
                      priority: _priority,
                      neededBy: _neededBy,
                      outfitIds: base.outfitIds,
                      status: base.status,
                      product: base.product,
                      createdAt: base.createdAt,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ nearby

class NearbySearchView extends ConsumerStatefulWidget {
  const NearbySearchView({super.key, this.initialQuery});
  final String? initialQuery;

  @override
  ConsumerState<NearbySearchView> createState() => _NearbySearchViewState();
}

class _NearbySearchViewState extends ConsumerState<NearbySearchView> {
  late final _query = TextEditingController(text: widget.initialQuery);
  bool _inCentre = true;
  int _radius = 2000;
  ShoppingCentre? _centre;
  List<ShoppingCentre> _centres = [];
  List<Product>? _results;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    ref.read(storeDirectoryProvider).centres().then((c) {
      if (!mounted) return;
      setState(() {
        _centres = c;
        _centre = c.isEmpty ? null : c.first;
      });
      if ((widget.initialQuery ?? '').isNotEmpty) _search();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final SearchArea area = _inCentre && _centre != null
        ? InCentre(_centre!)
        : NearMe(lat: -33.8688, lng: 151.2093, radiusM: _radius); // Placeholder until location is wired up.
    setState(() => _loading = true);
    final results = await ref.read(storeDirectoryProvider).search(_query.text, area);
    if (mounted) {
      setState(() {
        _results = results;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dir = ref.read(storeDirectoryProvider);
    final match = WardrobeMatch(ref.watch(wardrobeProvider), ref.watch(shoppingProvider));
    final t = Theme.of(context).textTheme;
    final results = _results;
    final byStore = <String, List<Product>>{};
    for (final p in results ?? const <Product>[]) {
      byStore.putIfAbsent(p.store.id, () => []).add(p);
    }

    return PageBody(
      maxWidth: 900,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (dir.isDemo)
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Demo stores'),
                subtitle: Text('These stores and products are samples. Live store data comes once retailer feeds are connected.'),
              ),
            ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Shopping centre'), icon: Icon(Icons.store_mall_directory)),
              ButtonSegment(value: false, label: Text('Near me'), icon: Icon(Icons.my_location)),
            ],
            selected: {_inCentre},
            onSelectionChanged: (s) => setState(() => _inCentre = s.first),
          ),
          const SizedBox(height: 12),
          if (_inCentre)
            DropdownButtonFormField<ShoppingCentre>(
              initialValue: _centre,
              key: ValueKey(_centres.length),
              decoration: const InputDecoration(labelText: 'Centre', border: OutlineInputBorder()),
              items: [
                for (final c in _centres) DropdownMenuItem(value: c, child: Text('${c.name} · ${c.suburb}')),
              ],
              onChanged: (c) => setState(() => _centre = c),
            )
          else
            Row(children: [
              const Text('Within'),
              const SizedBox(width: 12),
              DropdownButton<int>(
                value: _radius,
                items: const [
                  DropdownMenuItem(value: 500, child: Text('500 m')),
                  DropdownMenuItem(value: 2000, child: Text('2 km')),
                  DropdownMenuItem(value: 5000, child: Text('5 km')),
                  DropdownMenuItem(value: 10000, child: Text('10 km')),
                ],
                onChanged: (v) => setState(() => _radius = v ?? _radius),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('Using your location is coming next.', style: t.bodySmall)),
            ]),
          const SizedBox(height: 12),
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Search e.g. white linen shirt',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final s in ref.watch(shoppingProvider).where((s) => s.status == ShoppingStatus.toBuy).take(5))
              ActionChip(
                avatar: const Icon(Icons.checklist, size: 16),
                label: Text(s.description),
                onPressed: () {
                  _query.text = [if (s.colour != null) s.colour!.split(' or ').first, s.category?.label ?? s.description]
                      .join(' ');
                  _search();
                },
              ),
          ]),
          const SizedBox(height: 16),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (!_loading && results != null && results.isEmpty)
            const EmptyState(icon: Icons.search_off, title: 'Nothing found here', message: 'Try other words or another area.'),
          for (final entry in byStore.entries) ...[
            Text(entry.value.first.store.name, style: t.titleMedium),
            Text(entry.value.first.store.locationLabel, style: t.bodySmall),
            const SizedBox(height: 8),
            for (final p in entry.value) _ProductTile(product: p, match: match),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}

class _ProductTile extends ConsumerWidget {
  const _ProductTile({required this.product, required this.match});
  final Product product;
  final WardrobeMatch match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final goesWith = match.goesWith(product);
    final similar = match.similarOwned(product);
    final onList = match.listMatches(product);
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              ItemPhoto(category: product.category, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(product.name, style: t.titleSmall),
                  if (product.price != null) Text('\$${product.price!.toStringAsFixed(2)}', style: t.bodyMedium),
                  Text(product.availability.label,
                      style: t.bodySmall?.copyWith(
                          color: product.availability == Availability.inStock ? Colors.green.shade700 : null)),
                  if (product.sizes.isNotEmpty) Text('Sizes ${product.sizes.join(', ')}', style: t.bodySmall),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if (onList.isNotEmpty)
                Chip(
                  avatar: const Icon(Icons.checklist, size: 16),
                  label: Text('On your list: ${onList.first.description}'),
                  backgroundColor: scheme.primaryContainer,
                ),
              if (goesWith.isNotEmpty)
                Chip(label: Text('Goes with ${goesWith.length} thing${goesWith.length == 1 ? '' : 's'} you own')),
              if (similar.isNotEmpty)
                Chip(
                  avatar: const Icon(Icons.warning_amber, size: 16),
                  label: Text('Similar to your ${similar.first.name}'),
                ),
            ]),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('Add to list'),
                onPressed: () async {
                  final list = ref.read(shoppingProvider.notifier);
                  if (list.hasOpen(product.name)) {
                    showSnack(context, 'Already on your shopping list');
                    return;
                  }
                  // A specific product replaces a matching general need.
                  final need = onList.where((s) => s.kind == ShoppingKind.generic).firstOrNull;
                  await list.save(ShoppingItem(
                    id: need?.id ?? newId(),
                    kind: ShoppingKind.product,
                    description: product.name,
                    category: product.category,
                    colour: product.colours.firstOrNull,
                    budgetMax: need?.budgetMax,
                    size: need?.size,
                    priority: need?.priority ?? 2,
                    neededBy: need?.neededBy,
                    outfitIds: need?.outfitIds ?? const [],
                    product: ProductRef(
                      storeName: product.store.name,
                      productName: product.name,
                      price: product.price,
                      url: product.url,
                      productId: product.id,
                    ),
                    createdAt: need?.createdAt,
                  ));
                  if (context.mounted) showSnack(context, 'Added ${product.name} to your shopping list');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
