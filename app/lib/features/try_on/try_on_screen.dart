import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/outfit.dart';
import '../../services/ai/ai_provider.dart';
import '../../services/providers.dart';
import '../../services/try_on.dart';
import '../../widgets/common.dart';

/// "Show on me": the outfit on the user, in a chosen pose and scene, from four angles.
class TryOnScreen extends ConsumerStatefulWidget {
  const TryOnScreen({super.key, required this.outfit});
  final Outfit outfit;

  @override
  ConsumerState<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends ConsumerState<TryOnScreen> {
  final _pages = PageController();
  TryOnPose _pose = TryOnPose.standing;
  TryOnScene _scene = TryOnScene.studio;
  TryOnAngle _angle = TryOnAngle.front;

  final Map<String, Uint8List> _shown = {};
  final Set<String> _making = {};
  final Map<String, String> _errors = {};

  TryOnService get _svc => ref.read(tryOnServiceProvider);

  String _key(TryOnAngle a) => _svc.key(widget.outfit, ref.read(profileProvider), _pose, _scene, a);

  Uint8List? _picture(TryOnAngle a) {
    final k = _key(a);
    return _shown[k] ??= _svc.cached(k) ?? Uint8List(0);
  }

  bool _has(TryOnAngle a) => _picture(a)!.isNotEmpty;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Makes the picture for [a]. Other angles are matched to the front picture,
  /// so that is made first if needed.
  Future<void> _make(TryOnAngle a) async {
    if (a != TryOnAngle.front && !_has(TryOnAngle.front)) {
      await _make(TryOnAngle.front);
      if (!_has(TryOnAngle.front)) return;
    }
    final k = _key(a);
    if (_making.contains(k)) return;
    setState(() {
      _making.add(k);
      _errors.remove(k);
    });
    try {
      final profile = ref.read(profileProvider);
      final jpeg = await ref.read(aiProvider).tryOn(TryOnRequest(
            personPhotos: _svc.personPhotos(profile),
            pieces: _svc.pieces(widget.outfit, ref.read(wardrobeProvider)),
            pose: _pose,
            scene: _scene,
            angle: a,
            reference: a == TryOnAngle.front ? null : _picture(TryOnAngle.front),
            heightCm: profile.heightCm,
          ));
      await _svc.keep(k, jpeg);
      _shown[k] = jpeg;
    } on TaggingException catch (e) {
      _errors[k] = e.message;
    } catch (_) {
      _errors[k] = 'Couldn\'t make the picture. Try again.';
    } finally {
      if (mounted) setState(() => _making.remove(k));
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
    final pieces = _svc.pieces(widget.outfit, ref.watch(wardrobeProvider));

    final picture = LayoutBuilder(builder: (context, box) {
      final h = (MediaQuery.sizeOf(context).height * 0.62).clamp(320.0, 760.0);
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
      Text('Wearing', style: t.titleSmall),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in pieces)
          Chip(
            avatar: p.colour == null ? null : ColourDot(p.colour!),
            label: Text(p.description),
          ),
      ]),
      const SizedBox(height: 8),
      Text(
        'Pieces you own are matched to your photos of them. Pieces you don\'t own are drawn from their description.',
        style: t.bodySmall,
      ),
    ]);

    return Scaffold(
      appBar: AppBar(title: Text('Show on me · ${widget.outfit.title}')),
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

  Widget _page(TryOnAngle a, bool canMake) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final k = _key(a);
    final img = _picture(a)!;
    final Widget child;
    if (_making.contains(k)) {
      child = Column(mainAxisSize: MainAxisSize.min, children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text('Making your picture…', style: t.titleSmall),
        Text('About 30 seconds', style: t.bodySmall),
      ]);
    } else if (img.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.memory(img, fit: BoxFit.cover, gaplessPlayback: true),
      );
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
