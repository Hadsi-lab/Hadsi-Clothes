import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/outfit.dart';
import '../../models/wardrobe_item.dart';
import '../../services/ai/ai_provider.dart';
import '../../services/ideas/idea_catalogue.dart';
import '../../services/providers.dart';
import '../../services/try_on.dart';
import '../../widgets/common.dart';
import '../../widgets/picture_viewer.dart';

/// "Show on me": the outfit on the user, in a chosen pose and scene, from four angles.
class TryOnScreen extends ConsumerStatefulWidget {
  const TryOnScreen({super.key, required this.outfit, this.makeNow = false});
  final Outfit outfit;

  /// Start making the front picture straight away (opened from "See it on you").
  final bool makeNow;

  @override
  ConsumerState<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends ConsumerState<TryOnScreen> {
  final _pages = PageController();
  late Outfit _outfit = widget.outfit;
  bool _changed = false;
  TryOnPose _pose = TryOnPose.standing;
  TryOnScene _scene = TryOnScene.studio;
  TryOnAngle _angle = TryOnAngle.front;

  /// Pictures by storage key (full quality or draft); empty = none.
  final Map<String, Uint8List> _shown = {};
  final Set<String> _making = {};
  final Set<String> _sharpening = {};
  final Map<String, String> _errors = {};

  TryOnService get _svc => ref.read(tryOnServiceProvider);

  String _key(TryOnAngle a) => _svc.key(_outfit, ref.read(profileProvider), _pose, _scene, a);

  Uint8List? _stored(String k) {
    final v = _shown[k] ??= _svc.cached(k) ?? Uint8List(0);
    return v.isEmpty ? null : v;
  }

  /// The picture for [a]: full quality if made, else the quick draft.
  ({Uint8List image, bool draft})? _picture(TryOnAngle a) {
    final k = _key(a);
    if (_stored(k) case final full?) return (image: full, draft: false);
    if (_stored(TryOnService.draftKey(k)) case final d?) return (image: d, draft: true);
    return null;
  }

  bool _has(TryOnAngle a) => _picture(a) != null;

  @override
  void initState() {
    super.initState();
    if (widget.makeNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(profileProvider).readyForTryOn && ref.read(aiProvider).canTryOn && !_has(TryOnAngle.front)) {
          _make(TryOnAngle.front);
        }
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Puts [item] (owned) or [idea] (to buy) in [slot].
  void _choose(OutfitSlot slot, {WardrobeItem? item, IdeaPiece? idea}) {
    final others = _outfit.missing.where((m) => m.slot != slot).toList();
    setState(() {
      _changed = true;
      _outfit = item != null
          ? _outfit.copyWith(items: {..._outfit.items, slot: item.id}, missing: others, source: OutfitSource.manual)
          : _outfit.copyWith(
              items: Map.of(_outfit.items)..remove(slot),
              missing: [...others, MissingPiece(slot: slot, description: idea!.name, colour: idea.colour)],
              source: OutfitSource.manual,
            );
    });
  }

  Future<void> _save() async {
    final o = _outfit.copyWith(saved: true);
    await ref.read(outfitsProvider.notifier).save(o);
    ref.read(outfitRequestProvider.notifier).replaceResult(o);
    setState(() {
      _outfit = o;
      _changed = false;
    });
    if (mounted) showSnack(context, 'Outfit saved');
  }

  /// Makes a quick draft picture for [a], or with [sharpen] remakes its draft at full quality.
  /// Other angles are matched to the front picture, so that is made first if needed.
  Future<void> _make(TryOnAngle a, {bool sharpen = false}) async {
    if (!sharpen && a != TryOnAngle.front && !_has(TryOnAngle.front)) {
      await _make(TryOnAngle.front);
      if (!_has(TryOnAngle.front)) return;
    }
    final k = _key(a);
    if (_making.contains(k)) return;
    final current = _picture(a);
    setState(() {
      _making.add(k);
      if (sharpen) _sharpening.add(k);
      _errors.remove(k);
    });
    try {
      final profile = ref.read(profileProvider);
      final jpeg = await ref.read(aiProvider).tryOn(TryOnRequest(
            personPhotos: _svc.personPhotos(profile),
            pieces: _svc.pieces(_outfit, ref.read(wardrobeProvider)),
            pose: _pose,
            scene: _scene,
            angle: a,
            reference: sharpen ? current?.image : (a == TryOnAngle.front ? null : _picture(TryOnAngle.front)?.image),
            draft: !sharpen,
            refine: sharpen && current != null,
            heightCm: profile.heightCm,
            weightKg: profile.weightKg,
            bodyShape: profile.shape == null ? null : '${profile.shape!.label.toLowerCase()} (${profile.shape!.description.toLowerCase()})',
          ));
      final store = sharpen ? k : TryOnService.draftKey(k);
      await _svc.keep(store, jpeg);
      _shown[store] = jpeg;
    } on TaggingException catch (e) {
      _errors[k] = e.message;
    } catch (_) {
      _errors[k] = 'Couldn\'t make the picture. Try again.';
    } finally {
      if (mounted) {
        setState(() {
          _making.remove(k);
          _sharpening.remove(k);
        });
      }
    }
  }

  /// True while the picture area is turning to an angle chosen with a button,
  /// so the pages it passes on the way aren't made.
  bool _turning = false;

  void _onPageChanged(int i) {
    if (!_turning) _goTo(TryOnAngle.values[i]);
  }

  Future<void> _goTo(TryOnAngle a) async {
    setState(() => _angle = a);
    if (_pages.hasClients && _pages.page?.round() != a.index) {
      _turning = true;
      await _pages.animateToPage(a.index, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      _turning = false;
    }
    // Turning to a new angle after the front exists makes it straight away.
    if (!_has(a) && _has(TryOnAngle.front) && _errors[_key(a)] == null) _make(a);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final ai = ref.watch(aiProvider);
    final t = Theme.of(context).textTheme;
    final wardrobe = ref.watch(wardrobeProvider);

    final picture = LayoutBuilder(builder: (context, box) {
      // As large as fits: the full width on phones, nearly the full height on wide screens.
      final screen = MediaQuery.sizeOf(context);
      final h = (box.maxWidth >= 500 ? screen.height - 140 : screen.height * 0.78).clamp(360.0, 1400.0);
      final w = (h * 2 / 3).clamp(0.0, box.maxWidth);
      return Center(
        child: SizedBox(
          width: w,
          height: w * 3 / 2,
          child: Stack(children: [
            PageView(
              controller: _pages,
              onPageChanged: _onPageChanged,
              children: [for (final a in TryOnAngle.values) _page(a, profile.readyForTryOn && ai.canTryOn)],
            ),
            if (_angle.index > 0)
              Positioned(
                left: 4,
                top: 0,
                bottom: 0,
                child: Center(
                  child: IconButton.filledTonal(
                    tooltip: 'Turn left',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _goTo(TryOnAngle.values[_angle.index - 1]),
                  ),
                ),
              ),
            if (_angle.index < TryOnAngle.values.length - 1)
              Positioned(
                right: 4,
                top: 0,
                bottom: 0,
                child: Center(
                  child: IconButton.filledTonal(
                    tooltip: 'Turn right',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => _goTo(TryOnAngle.values[_angle.index + 1]),
                  ),
                ),
              ),
          ]),
        ),
      );
    });

    final controls = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!ai.canTryOn)
        const _Notice(
          icon: Icons.cloud_off,
          text: 'Pictures need the Wearwise server, which isn\'t connected in this version. '
              'You can still set up your photos and choose poses and scenes.',
        ),
      if (!profile.readyForTryOn)
        _Notice(
          icon: Icons.person_add_alt,
          text: 'Add a face photo and a full-body photo of yourself to see outfits on you.',
          action: TextButton(onPressed: () => context.push('/profile'), child: const Text('Add my photos')),
        ),
      Text('Turn', style: t.titleSmall),
      const SizedBox(height: 6),
      SegmentedButton<TryOnAngle>(
        segments: [for (final a in TryOnAngle.values) ButtonSegment(value: a, label: Text(a.label))],
        selected: {_angle},
        showSelectedIcon: false,
        onSelectionChanged: (s) => _goTo(s.first),
      ),
      const SizedBox(height: 16),
      Text('Pose', style: t.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in TryOnPose.values)
          ChoiceChip(label: Text(p.label), selected: _pose == p, onSelected: (_) => setState(() => _pose = p)),
      ]),
      const SizedBox(height: 16),
      Text('Scene', style: t.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in TryOnScene.values)
          ChoiceChip(label: Text(s.label), selected: _scene == s, onSelected: (_) => setState(() => _scene = s)),
      ]),
      const SizedBox(height: 16),
      Text('Pieces', style: t.titleSmall),
      Text('Swipe to change any piece. Pick from your wardrobe or from new pieces to buy.', style: t.bodySmall),
      const SizedBox(height: 8),
      for (final slot in _slots())
        _PieceSwiper(
          key: ValueKey(slot),
          slot: slot,
          outfit: _outfit,
          wardrobe: wardrobe,
          audience: profile.style,
          onChoose: (item, idea) => _choose(slot, item: item, idea: idea),
        ),
      const SizedBox(height: 4),
      Text(
        'Pieces you own are matched to your photos of them. Pieces to buy are drawn from their description.',
        style: t.bodySmall,
      ),
    ]);

    return Scaffold(
      appBar: AppBar(
        title: Text('Show on me · ${_outfit.title}'),
        actions: [
          if (_changed || !_outfit.saved)
            TextButton.icon(onPressed: _save, icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save outfit')),
        ],
      ),
      body: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth >= 900) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Padding(padding: const EdgeInsets.all(16), child: picture)),
            SizedBox(width: 400, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: controls)),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(16), children: [picture, const SizedBox(height: 16), controls]);
      }),
    );
  }

  static const _slotOrder = [
    OutfitSlot.outerwear,
    OutfitSlot.top,
    OutfitSlot.onePiece,
    OutfitSlot.bottom,
    OutfitSlot.shoes,
    OutfitSlot.bag,
    OutfitSlot.accessory,
  ];

  /// The slots this outfit fills, owned or to buy.
  List<OutfitSlot> _slots() {
    final used = {..._outfit.items.keys, ..._outfit.missing.map((m) => m.slot)};
    return _slotOrder.where(used.contains).toList();
  }

  void _openViewer(TryOnAngle a) {
    final pic = _picture(a);
    if (pic == null) return;
    showPictureViewer(context, pic.image, title: '${_outfit.title} · ${a.label}');
  }

  Widget _page(TryOnAngle a, bool canMake) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final k = _key(a);
    final pic = _picture(a);
    if (pic != null) {
      final sharpening = _sharpening.contains(k);
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(fit: StackFit.expand, children: [
          GestureDetector(
            onTap: () => _openViewer(a),
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: Image.memory(pic.image, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filledTonal(
              tooltip: 'Full screen and zoom',
              icon: const Icon(Icons.zoom_out_map),
              onPressed: () => _openViewer(a),
            ),
          ),
          if (pic.draft)
            Positioned(
              top: 12,
              left: 12,
              child: Chip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.bolt, size: 16),
                label: const Text('Quick draft'),
                backgroundColor: scheme.surface.withValues(alpha: 0.9),
              ),
            ),
          if (sharpening)
            ColoredBox(
              color: Colors.black38,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text('Sharpening…', style: t.titleSmall),
                      Text('About 30 seconds', style: t.bodySmall),
                    ]),
                  ),
                ),
              ),
            )
          else if (pic.draft)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (_errors[k] case final e?)
                    Card(
                      color: scheme.errorContainer,
                      child: Padding(padding: const EdgeInsets.all(8), child: Text(e, style: t.bodySmall)),
                    ),
                  FilledButton.icon(
                    onPressed: canMake && !_making.contains(k) ? () => _make(a, sharpen: true) : null,
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Sharpen (about 30 s)'),
                  ),
                ]),
              ),
            ),
        ]),
      );
    }
    final Widget child;
    if (_making.contains(k)) {
      child = Column(mainAxisSize: MainAxisSize.min, children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text('Making a quick picture…', style: t.titleSmall),
        Text('About 15 seconds', style: t.bodySmall),
      ]);
    } else {
      final making = _making.isNotEmpty;
      child = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.accessibility_new, size: 56, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text('${a.label} · ${_pose.label} · ${_scene.label}', textAlign: TextAlign.center, style: t.titleSmall),
          if (_errors[k] case final e?) ...[
            const SizedBox(height: 8),
            Text(e, textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: scheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: canMake && !making ? () => _make(a) : null,
            icon: const Icon(Icons.auto_awesome),
            label: Text(_errors[k] != null ? 'Try again' : 'Make picture'),
          ),
          const SizedBox(height: 8),
          Text(
            'A quick draft first (about 15 s). Sharpen the ones you like.',
            textAlign: TextAlign.center,
            style: t.bodySmall,
          ),
          if (a != TryOnAngle.front && !_has(TryOnAngle.front)) ...[
            const SizedBox(height: 8),
            Text('The front view is made first so every angle matches.', textAlign: TextAlign.center, style: t.bodySmall),
          ],
        ]),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: _scene == TryOnScene.studio ? Colors.white : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            Icon(icon),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
            ?action,
          ]),
        ),
      );
}

/// One piece of the outfit (e.g. shoes): swipe through the user's own and
/// new pieces to buy, and tap one to wear it.
class _PieceSwiper extends StatefulWidget {
  const _PieceSwiper({
    super.key,
    required this.slot,
    required this.outfit,
    required this.wardrobe,
    required this.audience,
    required this.onChoose,
  });
  final OutfitSlot slot;
  final Outfit outfit;
  final List<WardrobeItem> wardrobe;
  final StyleAudience audience;
  final void Function(WardrobeItem? item, IdeaPiece? idea) onChoose;

  @override
  State<_PieceSwiper> createState() => _PieceSwiperState();
}

class _PieceSwiperState extends State<_PieceSwiper> {
  late bool _owned = widget.outfit.items.containsKey(widget.slot);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final slot = widget.slot;
    final currentId = widget.outfit.items[slot];
    final currentIdea = widget.outfit.missing.where((m) => m.slot == slot).firstOrNull?.description;
    final mine = widget.wardrobe.where((i) => i.isActive && slot.categories.contains(i.category)).toList()
      ..sort((a, b) => (b.id == currentId ? 1 : 0) - (a.id == currentId ? 1 : 0));
    final ideas = kIdeaPieces.where((p) => slot.categories.contains(p.category) && p.suits(widget.audience)).toList()
      ..sort((a, b) => (b.name == currentIdea ? 1 : 0) - (a.name == currentIdea ? 1 : 0));

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(slot.label, style: t.labelLarge)),
          SegmentedButton<bool>(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: true, label: Text('Yours (${mine.length})')),
              ButtonSegment(value: false, label: Text('To buy (${ideas.length})')),
            ],
            selected: {_owned},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _owned = s.first),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 150,
          child: _owned && mine.isEmpty
              ? Center(child: Text('No ${slot.label.toLowerCase()} in your wardrobe yet.', style: t.bodySmall))
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _owned ? mine.length : ideas.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    if (_owned) {
                      final item = mine[i];
                      return _Option(
                        label: item.name,
                        selected: item.id == currentId,
                        image: ItemPhoto.forItem(item, size: 92),
                        onTap: () => widget.onChoose(item, null),
                      );
                    }
                    final idea = ideas[i];
                    return _Option(
                      label: idea.name,
                      selected: idea.name == currentIdea,
                      image: _Swatch(colour: idea.colour),
                      onTap: () => widget.onChoose(null, idea),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.label, required this.selected, required this.image, required this.onTap});
  final String label;
  final bool selected;
  final Widget image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '$label, wearing' : label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ExcludeSemantics(
          child: Container(
            width: 100,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
            ),
            child: Column(children: [
              ClipRRect(borderRadius: BorderRadius.circular(9), child: SizedBox(width: 92, height: 92, child: image)),
              const SizedBox(height: 4),
              Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.colour});
  final String colour;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: colourByName(colour)?.color ?? scheme.surfaceContainerHighest,
      alignment: Alignment.bottomRight,
      padding: const EdgeInsets.all(6),
      child: CircleAvatar(
        radius: 13,
        backgroundColor: scheme.surface,
        child: Icon(Icons.shopping_bag_outlined, size: 15, color: scheme.primary),
      ),
    );
  }
}
