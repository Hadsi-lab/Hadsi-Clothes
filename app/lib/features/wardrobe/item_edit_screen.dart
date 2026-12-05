import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/wardrobe_item.dart';
import '../../services/providers.dart';
import '../../widgets/common.dart';

/// Add a new item (with several photos) or edit an existing one.
class ItemEditScreen extends ConsumerStatefulWidget {
  const ItemEditScreen({super.key, this.itemId, this.prefillName, this.prefillCategory, this.prefillColour});
  final String? itemId;
  final String? prefillName;
  final ItemCategory? prefillCategory;
  final String? prefillColour;

  @override
  ConsumerState<ItemEditScreen> createState() => _ItemEditScreenState();
}

class _ItemEditScreenState extends ConsumerState<ItemEditScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _size = TextEditingController();
  final _picker = ImagePicker();

  WardrobeItem? _existing;
  ItemCategory _category = ItemCategory.top;
  final List<String> _colours = [];
  ItemPattern _pattern = ItemPattern.plain;
  int _formality = 3;
  int _warmth = 2;
  bool _waterproof = false;
  bool _activewear = false;
  bool _favourite = false;
  ItemStatus _status = ItemStatus.active;
  final Set<Season> _seasons = {};
  final List<String> _photoIds = [];
  bool _busy = false;

  static const _photoHints = ['Front', 'Back', 'Label / tag', 'Detail', 'Worn'];

  @override
  void initState() {
    super.initState();
    final id = widget.itemId;
    final item = id == null ? null : ref.read(wardrobeProvider.notifier).byId(id);
    if (item != null) {
      _existing = item;
      _name.text = item.name;
      _brand.text = item.brand ?? '';
      _size.text = item.size ?? '';
      _category = item.category;
      _colours.addAll(item.colours);
      _pattern = item.pattern;
      _formality = item.formality;
      _warmth = item.warmth;
      _waterproof = item.waterproof;
      _activewear = item.activewear;
      _favourite = item.favourite;
      _status = item.status;
      _seasons.addAll(item.seasons);
      _photoIds.addAll(item.photoIds);
    } else {
      _name.text = widget.prefillName ?? '';
      _category = widget.prefillCategory ?? ItemCategory.top;
      if (widget.prefillColour != null && colourByName(widget.prefillColour!) != null) {
        _colours.add(widget.prefillColour!);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _brand.dispose();
    _size.dispose();
    super.dispose();
  }

  Future<void> _addPhotos(ImageSource source) async {
    try {
      final files = source == ImageSource.camera
          ? [?await _picker.pickImage(source: source, maxWidth: 1600, imageQuality: 85)]
          : await _picker.pickMultiImage(maxWidth: 1600, imageQuality: 85);
      if (files.isEmpty) return;
      setState(() => _busy = true);
      final notifier = ref.read(wardrobeProvider.notifier);
      final bytes = [for (final f in files) await f.readAsBytes()];
      for (final b in bytes) {
        _photoIds.add(await notifier.addPhoto(b));
      }
      // Ask the AI provider for tags on a brand-new item.
      if (_existing == null) {
        final tags = await ref.read(aiProvider).tagItem(bytes);
        if (tags != null && mounted) {
          if (_name.text.isEmpty && tags.name != null) _name.text = tags.name!;
          if (tags.category != null) _category = tags.category!;
          if (_colours.isEmpty) _colours.addAll(tags.colours);
          if (tags.pattern != null) _pattern = tags.pattern!;
          if (_brand.text.isEmpty && tags.brand != null) _brand.text = tags.brand!;
          if (tags.formality != null) _formality = tags.formality!;
        }
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Couldn\'t add photo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final notifier = ref.read(wardrobeProvider.notifier);
    final base = _existing ??
        WardrobeItem(id: newId(), name: _name.text.trim(), category: _category);
    final item = base.copyWith(
      name: _name.text.trim(),
      category: _category,
      colours: List.of(_colours),
      pattern: _pattern,
      formality: _formality,
      warmth: _warmth,
      waterproof: _waterproof,
      activewear: _activewear,
      favourite: _favourite,
      status: _status,
      seasons: _seasons.toList(),
      brand: _brand.text.trim().isEmpty ? null : _brand.text.trim(),
      size: _size.text.trim().isEmpty ? null : _size.text.trim(),
      photoIds: List.of(_photoIds),
    );
    await notifier.save(item);
    if (!mounted) return;
    showSnack(context, _existing == null ? 'Added ${item.name}' : 'Saved');
    if (_existing == null) {
      context.go('/wardrobe');
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_existing == null ? 'Add item' : 'Edit item'),
        actions: [TextButton(onPressed: _busy ? null : _save, child: const Text('Save'))],
      ),
      body: PageBody(
        maxWidth: 720,
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Photos', style: t.titleSmall),
              const SizedBox(height: 4),
              Text('Add several: ${_photoHints.join(', ')}.', style: t.bodySmall),
              const SizedBox(height: 8),
              SizedBox(
                height: 110,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final id in _photoIds)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Stack(children: [
                          ItemPhoto(photoId: id, size: 110),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: () => setState(() => _photoIds.remove(id)),
                            ),
                          ),
                        ]),
                      ),
                    _PhotoButton(icon: Icons.photo_camera, label: 'Camera', onTap: () => _addPhotos(ImageSource.camera)),
                    const SizedBox(width: 8),
                    _PhotoButton(icon: Icons.photo_library, label: 'Gallery', onTap: () => _addPhotos(ImageSource.gallery)),
                    if (_busy) const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Navy linen shirt'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ItemCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              const SizedBox(height: 16),
              Text('Colours (main colour first)', style: t.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in kColours)
                    FilterChip(
                      avatar: ColourDot(c.name),
                      label: Text(_colours.contains(c.name) && _colours.first == c.name ? '${c.name} (main)' : c.name),
                      selected: _colours.contains(c.name),
                      onSelected: (on) => setState(() => on ? _colours.add(c.name) : _colours.remove(c.name)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ItemPattern>(
                initialValue: _pattern,
                decoration: const InputDecoration(labelText: 'Pattern'),
                items: [for (final p in ItemPattern.values) DropdownMenuItem(value: p, child: Text(p.name))],
                onChanged: (v) => setState(() => _pattern = v ?? _pattern),
              ),
              const SizedBox(height: 16),
              _LabeledSlider(
                label: 'Formality',
                value: _formality,
                labels: const ['Very casual', 'Casual', 'Smart casual', 'Smart', 'Formal'],
                onChanged: (v) => setState(() => _formality = v),
              ),
              _LabeledSlider(
                label: 'Warmth',
                value: _warmth,
                labels: const ['Hot days', 'Warm', 'Mild', 'Cool', 'Cold'],
                onChanged: (v) => setState(() => _warmth = v),
              ),
              Text('Seasons (none = all year)', style: t.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final s in Season.values)
                  FilterChip(
                    label: Text(s.name),
                    selected: _seasons.contains(s),
                    onSelected: (on) => setState(() => on ? _seasons.add(s) : _seasons.remove(s)),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Waterproof'),
                value: _waterproof,
                onChanged: (v) => setState(() => _waterproof = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Activewear'),
                subtitle: const Text('For running, gym and sport'),
                value: _activewear,
                onChanged: (v) => setState(() => _activewear = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Favourite'),
                value: _favourite,
                onChanged: (v) => setState(() => _favourite = v),
              ),
              Row(children: [
                Expanded(child: TextFormField(controller: _brand, decoration: const InputDecoration(labelText: 'Brand'))),
                const SizedBox(width: 12),
                Expanded(child: TextFormField(controller: _size, decoration: const InputDecoration(labelText: 'Size'))),
              ]),
              const SizedBox(height: 12),
              DropdownButtonFormField<ItemStatus>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: ItemStatus.active, child: Text('In use')),
                  DropdownMenuItem(value: ItemStatus.repair, child: Text('Needs repair')),
                  DropdownMenuItem(value: ItemStatus.outgrown, child: Text('Outgrown')),
                  DropdownMenuItem(value: ItemStatus.donated, child: Text('Donated / sold')),
                ],
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Save item')),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 110,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon), const SizedBox(height: 4), Text(label)]),
        ),
      );
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({required this.label, required this.value, required this.labels, required this.onChanged});
  final String label;
  final int value;
  final List<String> labels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label: ${labels[value - 1]}', style: Theme.of(context).textTheme.titleSmall),
          Slider(
            value: value.toDouble(),
            min: 1,
            max: 5,
            divisions: 4,
            label: labels[value - 1],
            onChanged: (v) => onChanged(v.round()),
          ),
        ],
      );
}
