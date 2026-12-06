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
      appBar: AppBar(title: const Text('Your style and photos')),
      body: PageBody(
        maxWidth: 720,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Suggest clothes from', style: t.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<StyleAudience>(
            segments: [for (final a in StyleAudience.values) ButtonSegment(value: a, label: Text(a.label))],
            selected: {profile.style},
            showSelectedIcon: false,
            onSelectionChanged: (s) => notifier.save(profile.copyWith(style: s.first)),
          ),
          const SizedBox(height: 4),
          Text('Used for outfit ideas and shopping suggestions.', style: t.bodySmall),
          const SizedBox(height: 16),
          _HeightField(profile: profile),
          const Divider(height: 40),
          Text('Show outfits on you', style: t.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Add photos of yourself and Wearwise can show any outfit on you: standing, sitting or walking, '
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
            const SizedBox(height: 8),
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
          if (!ref.watch(aiProvider).canTryOn) ...[
            const SizedBox(height: 8),
            Text('Pictures need the Wearwise server, which isn\'t connected in this version. '
                'You can add your photos now and use them later.', style: t.bodySmall),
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

class _HeightField extends ConsumerStatefulWidget {
  const _HeightField({required this.profile});
  final BodyProfile profile;

  @override
  ConsumerState<_HeightField> createState() => _HeightFieldState();
}

class _HeightFieldState extends ConsumerState<_HeightField> {
  late final _c = TextEditingController(text: widget.profile.heightCm?.toString() ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Height (cm, optional)',
          helperText: 'Helps pictures of you look the right proportions',
          border: OutlineInputBorder(),
        ),
        onChanged: (v) {
          final n = int.tryParse(v.trim());
          final p = ref.read(profileProvider);
          ref.read(profileProvider.notifier).save(
              n != null && n >= 90 && n <= 230 ? p.copyWith(heightCm: n) : p.copyWith(clearHeight: true));
        },
      );
}
