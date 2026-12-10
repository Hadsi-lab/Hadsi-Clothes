import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/wardrobe_item.dart';
import '../../services/product_import.dart';
import '../../services/ai/ai_provider.dart';
import '../../services/photo_cleaner.dart';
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
  final _material = TextEditingController();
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

  // Photo tagging
  bool _tagging = false;
  _TagOutcome? _tagOutcome;

  /// Fields the user changed by hand; tagging never overwrites these.
  final Set<_Field> _touched = {};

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
      _material.text = item.material ?? '';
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
    _material.dispose();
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
      final bytes = [for (final f in files) await cleanPhoto(await f.readAsBytes())];
      for (final b in bytes) {
        _photoIds.add(await notifier.addPhoto(b));
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Couldn\'t add photo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // New items: fill in the details from the first photos automatically.
    if (mounted && _existing == null && _tagOutcome == null && ref.read(aiProvider).canTagPhotos) {
      await _analysePhotos();
    }
  }

  void _touch(_Field f) => _touched.add(f);

  _FormSnapshot _snapshot() => _FormSnapshot(
        name: _name.text,
        brand: _brand.text,
        size: _size.text,
        material: _material.text,
        category: _category,
        colours: List.of(_colours),
        pattern: _pattern,
        formality: _formality,
        warmth: _warmth,
        waterproof: _waterproof,
        activewear: _activewear,
        seasons: Set.of(_seasons),
      );

  void _restore(_FormSnapshot f) {
    _name.text = f.name;
    _brand.text = f.brand;
    _size.text = f.size;
    _material.text = f.material;
    _category = f.category;
    _colours
      ..clear()
      ..addAll(f.colours);
    _pattern = f.pattern;
    _formality = f.formality;
    _warmth = f.warmth;
    _waterproof = f.waterproof;
    _activewear = f.activewear;
    _seasons
      ..clear()
      ..addAll(f.seasons);
  }

  /// Sends the item's photos to the AI provider and fills in what it sees,
  /// leaving alone anything the user has typed or picked themselves.
  Future<void> _analysePhotos() async {
    final store = ref.read(localStoreProvider);
    final photos = [for (final id in _photoIds) ?store.photo(id)];
    if (photos.isEmpty) return;
    setState(() {
      _tagging = true;
      _tagOutcome = null;
    });
    try {
      final tags = await ref.read(aiProvider).tagItem(photos);
      if (!mounted) return;
      if (tags == null) return;
      if (!tags.isClothing) {
        setState(() => _tagOutcome = const _TagOutcome.notClothing());
        return;
      }
      final before = _snapshot();
      final filled = _apply(tags);
      setState(() => _tagOutcome = _TagOutcome.applied(tags, before, filled));
    } on TaggingException catch (e) {
      if (mounted) setState(() => _tagOutcome = _TagOutcome.failed(e));
    } catch (_) {
      if (mounted) {
        setState(() => _tagOutcome = const _TagOutcome.failed(
            TaggingException(TaggingFailure.failed, 'Photo tagging isn\'t working right now.')));
      }
    } finally {
      if (mounted) setState(() => _tagging = false);
    }
  }

  /// Returns how many fields were filled in.
  int _apply(ItemTags t) {
    var n = 0;
    bool free(_Field f) => !_touched.contains(f);
    void text(_Field f, TextEditingController c, String? v) {
      if (v != null && free(f) && c.text != v) {
        c.text = v;
        n++;
      }
    }

    text(_Field.name, _name, t.name);
    text(_Field.brand, _brand, t.brand);
    text(_Field.size, _size, t.size);
    text(_Field.material, _material, t.material);
    void set<T>(_Field f, T? v, T current, void Function(T) assign) {
      if (v != null && free(f) && v != current) {
        assign(v);
        n++;
      }
    }

    set(_Field.category, t.category, _category, (v) => _category = v);
    set(_Field.pattern, t.pattern, _pattern, (v) => _pattern = v);
    set(_Field.formality, t.formality, _formality, (v) => _formality = v);
    set(_Field.warmth, t.warmth, _warmth, (v) => _warmth = v);
    set(_Field.waterproof, t.waterproof, _waterproof, (v) => _waterproof = v);
    set(_Field.activewear, t.activewear, _activewear, (v) => _activewear = v);
    if (t.colours.isNotEmpty && free(_Field.colours) && !listEquals(t.colours, _colours)) {
      _colours
        ..clear()
        ..addAll(t.colours);
      n++;
    }
    final seasons = t.seasons;
    if (seasons != null && free(_Field.seasons) && !setEquals(seasons.toSet(), _seasons)) {
      _seasons
        ..clear()
        ..addAll(seasons);
      n++;
    }
    return n;
  }

  void _undoTags() {
    final o = _tagOutcome;
    if (o?.before == null) return;
    setState(() {
      _restore(o!.before!);
      _tagOutcome = null;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final notifier = ref.read(wardrobeProvider.notifier);
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final old = _existing;
    final item = WardrobeItem(
      id: old?.id ?? newId(),
      profileId: old?.profileId ?? 'me',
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
      brand: opt(_brand),
      size: opt(_size),
      material: opt(_material),
      photoIds: List.of(_photoIds),
      wornDates: old?.wornDates ?? const [],
      createdAt: old?.createdAt,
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
        actions: [TextButton(onPressed: _busy || _tagging ? null : _save, child: const Text('Save'))],
      ),
      body: PageBody(
        maxWidth: 720,
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_existing == null && ref.watch(productReaderProvider) != null) ...[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.link),
                    title: const Text('Bought it online?'),
                    subtitle: const Text('Paste the product link and pick the colours and sizes you own.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go('/wardrobe/import'),
                  ),
                ),
                const SizedBox(height: 16),
              ],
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
              if (ref.watch(aiProvider).canTagPhotos && _photoIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                _TagPanel(
                  tagging: _tagging,
                  outcome: _tagOutcome,
                  onAnalyse: _busy ? null : _analysePhotos,
                  onUndo: _undoTags,
                  onDismiss: () => setState(() => _tagOutcome = null),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                onChanged: (_) => _touch(_Field.name),
                decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Navy linen shirt'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ItemCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
                onChanged: (v) => setState(() {
                  _touch(_Field.category);
                  _category = v ?? _category;
                }),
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
                      onSelected: (on) => setState(() {
                        _touch(_Field.colours);
                        on ? _colours.add(c.name) : _colours.remove(c.name);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ItemPattern>(
                initialValue: _pattern,
                decoration: const InputDecoration(labelText: 'Pattern'),
                items: [for (final p in ItemPattern.values) DropdownMenuItem(value: p, child: Text(p.name))],
                onChanged: (v) => setState(() {
                  _touch(_Field.pattern);
                  _pattern = v ?? _pattern;
                }),
              ),
              const SizedBox(height: 16),
              _LabeledSlider(
                label: 'Formality',
                value: _formality,
                labels: const ['Very casual', 'Casual', 'Smart casual', 'Smart', 'Formal'],
                onChanged: (v) => setState(() {
                  _touch(_Field.formality);
                  _formality = v;
                }),
              ),
              _LabeledSlider(
                label: 'Warmth',
                value: _warmth,
                labels: const ['Hot days', 'Warm', 'Mild', 'Cool', 'Cold'],
                onChanged: (v) => setState(() {
                  _touch(_Field.warmth);
                  _warmth = v;
                }),
              ),
              Text('Seasons (none = all year)', style: t.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final s in Season.values)
                  FilterChip(
                    label: Text(s.name),
                    selected: _seasons.contains(s),
                    onSelected: (on) => setState(() {
                      _touch(_Field.seasons);
                      on ? _seasons.add(s) : _seasons.remove(s);
                    }),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Waterproof'),
                value: _waterproof,
                onChanged: (v) => setState(() {
                  _touch(_Field.waterproof);
                  _waterproof = v;
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Activewear'),
                subtitle: const Text('For running, gym and sport'),
                value: _activewear,
                onChanged: (v) => setState(() {
                  _touch(_Field.activewear);
                  _activewear = v;
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Favourite'),
                value: _favourite,
                onChanged: (v) => setState(() => _favourite = v),
              ),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _brand,
                    onChanged: (_) => _touch(_Field.brand),
                    decoration: const InputDecoration(labelText: 'Brand'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _size,
                    onChanged: (_) => _touch(_Field.size),
                    decoration: const InputDecoration(labelText: 'Size'),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                controller: _material,
                onChanged: (_) => _touch(_Field.material),
                decoration: const InputDecoration(labelText: 'Material', hintText: 'e.g. 100% linen'),
              ),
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
              FilledButton(onPressed: _busy || _tagging ? null : _save, child: const Text('Save item')),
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

enum _Field { name, category, colours, pattern, formality, warmth, waterproof, activewear, seasons, brand, size, material }

class _FormSnapshot {
  const _FormSnapshot({
    required this.name,
    required this.brand,
    required this.size,
    required this.material,
    required this.category,
    required this.colours,
    required this.pattern,
    required this.formality,
    required this.warmth,
    required this.waterproof,
    required this.activewear,
    required this.seasons,
  });
  final String name, brand, size, material;
  final ItemCategory category;
  final List<String> colours;
  final ItemPattern pattern;
  final int formality, warmth;
  final bool waterproof, activewear;
  final Set<Season> seasons;
}

/// What happened the last time photos were analysed.
class _TagOutcome {
  const _TagOutcome.applied(ItemTags this.tags, _FormSnapshot this.before, this.filled) : error = null;
  const _TagOutcome.notClothing()
      : tags = null,
        before = null,
        filled = 0,
        error = null;
  const _TagOutcome.failed(TaggingException this.error)
      : tags = null,
        before = null,
        filled = 0;

  final ItemTags? tags;
  final _FormSnapshot? before;
  final int filled;
  final TaggingException? error;
}

class _TagPanel extends StatelessWidget {
  const _TagPanel({
    required this.tagging,
    required this.outcome,
    required this.onAnalyse,
    required this.onUndo,
    required this.onDismiss,
  });
  final bool tagging;
  final _TagOutcome? outcome;
  final VoidCallback? onAnalyse;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final o = outcome;
    if (tagging) {
      return const Card(
        child: ListTile(
          leading: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          title: Text('Analysing photos…'),
          subtitle: Text('Filling in the details for you'),
        ),
      );
    }
    if (o == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: onAnalyse,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Fill in from photos'),
        ),
      );
    }
    final (IconData icon, Color colour, String title, String body) = switch (o) {
      _TagOutcome(tags: final t?) => (
          Icons.auto_awesome,
          scheme.primaryContainer,
          o.filled == 0 ? 'Nothing new to fill in' : 'Filled in from your photos — please check',
          [
            if (o.filled > 0) '${o.filled} field${o.filled == 1 ? '' : 's'} updated. Anything you\'d set yourself was left alone.',
            if (t.confidence == TagConfidence.low) 'The photos were hard to read, so double-check everything.',
            if (t.brand == null) 'Add a photo of the label to pick up brand, size and fabric.',
          ].join(' '),
        ),
      _TagOutcome(error: null) => (
          Icons.help_outline,
          scheme.secondaryContainer,
          'This doesn\'t look like clothing',
          'Nothing was filled in. Try a clearer photo of the item on its own.',
        ),
      _TagOutcome(error: final e?) => (
          e.reason == TaggingFailure.signInRequired ? Icons.lock_outline : Icons.cloud_off,
          scheme.surfaceContainerHighest,
          'Couldn\'t fill in from photos',
          e.message,
        ),
    };
    return Card(
      color: colour,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
          ]),
          if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, right: 8), child: Text(body)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (o.before != null && o.filled > 0) TextButton(onPressed: onUndo, child: const Text('Undo')),
            if (o.error?.reason != TaggingFailure.signInRequired && o.error?.reason != TaggingFailure.limitReached)
              TextButton(onPressed: onAnalyse, child: Text(o.tags != null ? 'Analyse again' : 'Try again')),
            TextButton(onPressed: onDismiss, child: const Text('OK')),
          ]),
        ]),
      ),
    );
  }
}
