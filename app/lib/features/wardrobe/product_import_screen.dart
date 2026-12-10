import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/catalog.dart';
import '../../services/ai/ai_provider.dart';
import '../../services/product_import.dart';
import '../../widgets/common.dart';

/// Add clothes from a shop's product page: pick the colours (and sizes) you own;
/// each colour becomes its own wardrobe item with the shop's picture.
class ProductImportScreen extends ConsumerStatefulWidget {
  const ProductImportScreen({super.key, this.initialUrl});
  final String? initialUrl;

  @override
  ConsumerState<ProductImportScreen> createState() => _ProductImportScreenState();
}

class _ProductImportScreenState extends ConsumerState<ProductImportScreen> {
  late final _url = TextEditingController(text: widget.initialUrl);
  final _name = TextEditingController();
  final _size = TextEditingController();
  final _extra = TextEditingController();
  ShopProduct? _product;
  ItemCategory? _category;
  final List<ShopColour> _extraColours = [];

  /// Owned colours → chosen size (null = none chosen).
  final Map<String, String?> _owned = {};
  final Map<String, Uint8List?> _thumbs = {};
  bool _loading = false;
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl?.isNotEmpty ?? false) WidgetsBinding.instance.addPostFrameCallback((_) => _find());
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _size.dispose();
    _extra.dispose();
    super.dispose();
  }

  List<ShopColour> get _colours => [...?_product?.colours, ..._extraColours];

  Future<void> _find() async {
    final reader = ref.read(productReaderProvider);
    final url = _url.text.trim();
    if (reader == null || url.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _product = null;
      _owned.clear();
      _extraColours.clear();
    });
    try {
      final p = await reader.readProduct(url);
      _product = p;
      _name.text = p.name;
      _category = p.category;
      if (p.colours.length == 1) _owned[p.colours.first.name] = null;
    } on TaggingException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Couldn\'t read that page. Check the link, or add the item yourself.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The shop's picture, downloaded once through the server.
  Uint8List? _thumb(String? url) {
    if (url == null) return null;
    if (_thumbs.containsKey(url)) return _thumbs[url];
    _thumbs[url] = null;
    ref.read(productReaderProvider)?.productImage(url).then(
          (b) => mounted ? setState(() => _thumbs[url] = b) : null,
          onError: (_) => mounted ? setState(() => _thumbs[url] = Uint8List(0)) : null,
        );
    return null;
  }

  void _addColour() {
    final name = _extra.text.trim();
    if (name.isEmpty || _colours.any((c) => c.name.toLowerCase() == name.toLowerCase())) return;
    setState(() {
      _extraColours.add(ShopColour(name, null));
      _owned[name] = null;
      _extra.clear();
    });
  }

  Future<void> _add() async {
    final p = _product!;
    final general = _size.text.trim().isEmpty ? null : _size.text.trim();
    final owned = [
      for (final c in _colours)
        if (_owned.containsKey(c.name)) OwnedVariant(c.name, size: _owned[c.name] ?? general),
    ];
    if (owned.isEmpty) return;
    setState(() => _adding = true);
    try {
      final items = await ref.read(productImporterProvider).add(
            p,
            owned,
            name: _name.text.trim().isEmpty ? null : _name.text.trim(),
            category: _category,
          );
      if (!mounted) return;
      showSnack(context, items.length == 1 ? 'Added ${items.first.name}' : 'Added ${items.length} items');
      context.go('/wardrobe');
    } catch (e) {
      if (mounted) showSnack(context, 'Couldn\'t add: $e');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reader = ref.watch(productReaderProvider);
    final t = Theme.of(context).textTheme;
    final p = _product;
    return Scaffold(
      appBar: AppBar(title: const Text('Add from a shop link')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(
              'Paste a link to a product page. Pick the colours you own, and their sizes: '
              'each colour becomes its own item, with the shop\'s picture.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Product link',
                    hintText: 'https://www.uniqlo.com/au/en/products/…',
                    prefixIcon: Icon(Icons.link),
                  ),
                  onSubmitted: (_) => _find(),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: FilledButton(onPressed: reader == null || _loading ? null : _find, child: const Text('Find')),
              ),
            ]),
            if (reader == null) ...[
              const SizedBox(height: 12),
              Text('Adding from a link needs the Wearwise server and a Google or Microsoft sign-in.', style: t.bodySmall),
            ],
            if (_loading) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text('Reading the page…', style: t.bodySmall),
            ],
            if (_error case final e?) ...[
              const SizedBox(height: 16),
              Text(e, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/wardrobe/add'),
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('Add the item myself'),
                ),
              ),
            ],
            if (p != null) ...[
              const SizedBox(height: 20),
              TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<ItemCategory>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
                    onChanged: (c) => setState(() => _category = c),
                  ),
                ),
                if (p.brand != null) ...[
                  const SizedBox(width: 12),
                  Expanded(child: InputDecorator(decoration: const InputDecoration(labelText: 'Brand'), child: Text(p.brand!))),
                ],
              ]),
              const SizedBox(height: 20),
              Text('Which colours do you own?', style: t.titleMedium),
              if (_colours.isEmpty)
                Text('The page doesn\'t list colours. Add the ones you own below.', style: t.bodySmall),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in _colours)
                  _ColourTile(
                    name: c.name,
                    image: _thumb(c.image ?? p.imageFor(c.name)),
                    loading: (c.image ?? p.imageFor(c.name)) != null && _thumbs[c.image ?? p.imageFor(c.name)] == null,
                    selected: _owned.containsKey(c.name),
                    onTap: () => setState(() => _owned.containsKey(c.name) ? _owned.remove(c.name) : _owned[c.name] = null),
                  ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _extra,
                    decoration: const InputDecoration(labelText: 'Another colour you own', isDense: true),
                    onSubmitted: (_) => _addColour(),
                  ),
                ),
                IconButton(tooltip: 'Add colour', icon: const Icon(Icons.add), onPressed: _addColour),
              ]),
              if (_owned.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('Sizes', style: t.titleMedium),
                const SizedBox(height: 8),
                if (p.sizes.isEmpty)
                  TextField(controller: _size, decoration: const InputDecoration(labelText: 'Size (optional)', isDense: true))
                else
                  for (final c in _colours)
                    if (_owned.containsKey(c.name))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [
                          SizedBox(width: 110, child: Text(c.name, style: t.bodyMedium, overflow: TextOverflow.ellipsis)),
                          Expanded(
                            child: Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final s in p.sizes)
                                ChoiceChip(
                                  label: Text(s),
                                  selected: _owned[c.name] == s,
                                  onSelected: (on) => setState(() => _owned[c.name] = on ? s : null),
                                ),
                            ]),
                          ),
                        ]),
                      ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _owned.isEmpty || _adding ? null : _add,
                icon: _adding
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add),
                label: Text(_adding
                    ? 'Adding…'
                    : _owned.length <= 1
                        ? 'Add to wardrobe'
                        : 'Add ${_owned.length} items to wardrobe'),
              ),
              const SizedBox(height: 8),
              Text('You can change any details afterwards in your wardrobe.', style: t.bodySmall),
            ],
          ]),
        ),
      ),
    );
  }
}

class _ColourTile extends StatelessWidget {
  const _ColourTile({
    required this.name,
    required this.image,
    required this.loading,
    required this.selected,
    required this.onTap,
  });
  final String name;
  final bool loading;
  final Uint8List? image;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = colourByName(paletteColour(name) ?? '');
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 108,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 3 : 1),
          ),
          child: Column(children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
              child: SizedBox(
                width: 108,
                height: 132,
                child: Stack(fit: StackFit.expand, children: [
                  if (image != null && image!.isNotEmpty)
                    Image.memory(image!, fit: BoxFit.cover, gaplessPlayback: true)
                  else
                    ColoredBox(
                      color: palette?.color ?? scheme.surfaceContainerHighest,
                      child: loading
                          ? const Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                          : null,
                    ),
                  if (selected)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: scheme.primary,
                        child: Icon(Icons.check, size: 16, color: scheme.onPrimary),
                      ),
                    ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(6),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ),
          ]),
        ),
      ),
    );
  }
}
