import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/body_profile.dart';
import '../../services/ideas/idea_catalogue.dart';
import '../../services/photo_cleaner.dart';
import '../../services/providers.dart';
import '../../services/try_on.dart';
import '../../widgets/common.dart';

/// The user's style and the photos used to show outfits on them.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final t = Theme.of(context).textTheme;
    final notifier = ref.read(profileProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Your profile')),
      body: PageBody(
        maxWidth: 720,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('See outfits on you', style: t.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Add photos of yourself and Wearwise shows any outfit on you: standing, sitting or walking, '
            'in a studio or out and about, from the front, side and back.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 12),
          if (!profile.consented)
            const _ConsentCard()
          else ...[
            _PhotoSection(
              kind: ProfilePhotoKind.face,
              title: 'Face',
              tips: 'Clear, front-on, good light, no sunglasses. 1–2 photos.',
              photos: profile.of(ProfilePhotoKind.face),
              canAdd: profile.photos.length < BodyProfile.maxPhotos,
            ),
            const SizedBox(height: 16),
            _PhotoSection(
              kind: ProfilePhotoKind.body,
              title: 'Full body',
              tips: 'Head to toe, standing straight, fitted clothes, plain background. '
                  'Add a side-on photo too for better results. 1–4 photos.',
              photos: profile.of(ProfilePhotoKind.body),
              canAdd: profile.photos.length < BodyProfile.maxPhotos,
            ),
            const SizedBox(height: 16),
            Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: ListTile(
                leading: Icon(profile.readyForTryOn ? Icons.check_circle : Icons.info_outline),
                title: Text(profile.readyForTryOn ? 'Ready for Show on me' : 'Add at least one face and one full-body photo'),
                subtitle: const Text('More photos from different angles give more lifelike results.'),
              ),
            ),
          ],
          if (!ref.watch(aiProvider).canTryOn) ...[
            const SizedBox(height: 8),
            Text('Pictures need the Wearwise server, which isn\'t connected in this version. '
                'You can add your photos now and use them later.', style: t.bodySmall),
          ],
          const Divider(height: 40),
          Text('About you', style: t.titleLarge),
          const SizedBox(height: 4),
          Text('All optional. Used to get your proportions right in pictures and to suggest cuts and colours '
              'that suit you. Saved with your wardrobe in your own Drive or OneDrive.', style: t.bodySmall),
          const SizedBox(height: 16),
          Text('Suggest clothes from', style: t.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<StyleAudience>(
            segments: [for (final a in StyleAudience.values) ButtonSegment(value: a, label: Text(a.label))],
            selected: {profile.style},
            showSelectedIcon: false,
            onSelectionChanged: (s) => notifier.save(profile.copyWith(style: s.first)),
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _NumberField(
                label: 'Height (cm)',
                value: profile.heightCm,
                min: 90,
                max: 230,
                onChanged: (n) => notifier.save(n == null ? profile.copyWith(clearHeight: true) : profile.copyWith(heightCm: n)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _NumberField(
                label: 'Weight (kg)',
                value: profile.weightKg,
                min: 30,
                max: 250,
                onChanged: (n) => notifier.save(n == null ? profile.copyWith(clearWeight: true) : profile.copyWith(weightKg: n)),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          Text('Body shape', style: t.titleSmall),
          Text('Pick the closest. Tap again to clear.', style: t.bodySmall),
          const SizedBox(height: 8),
          _ShapePicker(
            selected: profile.shape,
            onChanged: (s) => notifier.save(s == null ? profile.copyWith(clearShape: true) : profile.copyWith(shape: s)),
          ),
          if (profile.consented) ...[
            const Divider(height: 40),
            TextButton.icon(
              icon: const Icon(Icons.no_photography_outlined),
              label: const Text('Stop using my photos and delete them'),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete your photos?'),
                    content: const Text('Your face and body photos are deleted from this device and your cloud storage. '
                        'Show on me stops working until you add them again.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                    ],
                  ),
                );
                if (ok == true) {
                  await notifier.withdrawConsent();
                  await ref.read(tryOnServiceProvider).clear();
                  if (context.mounted) showSnack(context, 'Photos deleted');
                }
              },
            ),
          ],
        ]),
      ),
    );
  }
}

class _ConsentCard extends ConsumerStatefulWidget {
  const _ConsentCard();

  @override
  ConsumerState<_ConsentCard> createState() => _ConsentCardState();
}

class _ConsentCardState extends ConsumerState<_ConsentCard> {
  bool _adult = false;
  bool _mine = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.privacy_tip_outlined),
            const SizedBox(width: 8),
            Text('Before you add photos', style: t.titleSmall),
          ]),
          const SizedBox(height: 8),
          const Text(
            '• Your photos are saved in your own Google Drive or OneDrive, like your wardrobe.\n'
            '• When you ask to see an outfit on you, your photos and the outfit are sent to the Wearwise server and '
            'an AI image service (OpenAI) to make the picture. They are not stored or used for training.\n'
            '• You can delete your photos at any time.',
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _mine,
            onChanged: (v) => setState(() => _mine = v ?? false),
            title: const Text('These will be photos of me'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _adult,
            onChanged: (v) => setState(() => _adult = v ?? false),
            title: const Text('I\'m 18 or older'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _adult && _mine
                ? () {
                    final n = ref.read(profileProvider.notifier);
                    n.save(ref.read(profileProvider).copyWith(tryOnConsentAt: DateTime.now().toUtc()));
                  }
                : null,
            child: const Text('I agree, add my photos'),
          ),
        ]),
      ),
    );
  }
}

class _PhotoSection extends ConsumerWidget {
  const _PhotoSection({
    required this.kind,
    required this.title,
    required this.tips,
    required this.photos,
    required this.canAdd,
  });
  final ProfilePhotoKind kind;
  final String title;
  final String tips;
  final List<ProfilePhoto> photos;
  final bool canAdd;

  Future<void> _add(BuildContext context, WidgetRef ref, ImageSource source) async {
    final picker = ImagePicker();
    try {
      final files = source == ImageSource.camera
          ? [?await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 88)]
          : await picker.pickMultiImage(maxWidth: 1600, imageQuality: 88);
      final n = ref.read(profileProvider.notifier);
      for (final f in files) {
        if (ref.read(profileProvider).photos.length >= BodyProfile.maxPhotos) break;
        await n.addPhoto(await cleanPhoto(await f.readAsBytes()), kind);
      }
    } catch (e) {
      if (context.mounted) showSnack(context, 'Couldn\'t add photo: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final h = kind == ProfilePhotoKind.face ? 110.0 : 165.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: t.titleSmall),
      Text(tips, style: t.bodySmall),
      const SizedBox(height: 8),
      SizedBox(
        height: h,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final p in photos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(width: 110, height: h, child: ItemPhoto(photoId: p.id, size: null)),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Remove photo',
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => ref.read(profileProvider.notifier).removePhoto(p.id),
                  ),
                ),
              ]),
            ),
          if (canAdd) ...[
            _AddButton(icon: Icons.photo_camera, label: 'Camera', height: h, onTap: () => _add(context, ref, ImageSource.camera)),
            const SizedBox(width: 8),
            _AddButton(icon: Icons.photo_library, label: 'Gallery', height: h, onTap: () => _add(context, ref, ImageSource.gallery)),
          ],
        ]),
      ),
    ]);
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.icon, required this.label, required this.height, required this.onTap});
  final IconData icon;
  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 110,
        height: height,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon), const SizedBox(height: 4), Text(label)]),
        ),
      );
}

/// A whole-number field that saves valid values as you type and clears the value when emptied.
class _NumberField extends StatefulWidget {
  const _NumberField({required this.label, required this.value, required this.min, required this.max, required this.onChanged});
  final String label;
  final int? value;
  final int min;
  final int max;
  final ValueChanged<int?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _c = TextEditingController(text: widget.value?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: widget.label, errorText: _error, border: const OutlineInputBorder()),
        onChanged: (v) {
          final text = v.trim();
          final n = int.tryParse(text);
          final ok = n != null && n >= widget.min && n <= widget.max;
          setState(() => _error = text.isEmpty || ok ? null : '${widget.min}–${widget.max}');
          if (text.isEmpty) widget.onChanged(null);
          if (ok) widget.onChanged(n);
        },
      );
}

class _ShapePicker extends StatelessWidget {
  const _ShapePicker({required this.selected, required this.onChanged});
  final BodyShape? selected;
  final ValueChanged<BodyShape?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final s in BodyShape.values)
        Semantics(
          button: true,
          selected: s == selected,
          label: '${s.label}: ${s.description}',
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onChanged(s == selected ? null : s),
            child: Container(
              width: 128,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: s == selected ? scheme.primaryContainer : null,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: s == selected ? scheme.primary : scheme.outlineVariant, width: s == selected ? 2 : 1),
              ),
              child: ExcludeSemantics(
                child: Column(children: [
                  SizedBox(
                    height: 72,
                    width: 48,
                    child: CustomPaint(painter: _ShapePainter(s, s == selected ? scheme.primary : scheme.onSurfaceVariant)),
                  ),
                  const SizedBox(height: 6),
                  Text(s.label, style: t.labelLarge, textAlign: TextAlign.center),
                  Text(s.description, style: t.bodySmall, textAlign: TextAlign.center, maxLines: 3),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// A simple outline: head, then shoulders, waist and hips at the shape's widths.
class _ShapePainter extends CustomPainter {
  _ShapePainter(this.shape, this.colour);
  final BodyShape shape;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, cx = w / 2;
    final (sh, wa, hi) = shape.widths;
    final paint = Paint()..color = colour;
    canvas.drawCircle(Offset(cx, h * 0.09), h * 0.08, paint);
    final y0 = h * 0.22, yw = h * 0.5, yh = h * 0.7, y1 = h;
    final path = Path()
      ..moveTo(cx - sh * w / 2, y0)
      ..lineTo(cx + sh * w / 2, y0)
      ..quadraticBezierTo(cx + (sh + wa) * w / 4, (y0 + yw) / 2, cx + wa * w / 2, yw)
      ..quadraticBezierTo(cx + (wa + hi) * w / 4, (yw + yh) / 2, cx + hi * w / 2, yh)
      ..lineTo(cx + hi * w / 2 * 0.8, y1)
      ..lineTo(cx + 2, y1)
      ..lineTo(cx, yh + (y1 - yh) * 0.2)
      ..lineTo(cx - 2, y1)
      ..lineTo(cx - hi * w / 2 * 0.8, y1)
      ..lineTo(cx - hi * w / 2, yh)
      ..quadraticBezierTo(cx - (wa + hi) * w / 4, (yw + yh) / 2, cx - wa * w / 2, yw)
      ..quadraticBezierTo(cx - (sh + wa) * w / 4, (y0 + yw) / 2, cx - sh * w / 2, y0)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.shape != shape || old.colour != colour;
}
