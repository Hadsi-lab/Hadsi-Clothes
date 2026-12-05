import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/catalog.dart';
import '../models/wardrobe_item.dart';

/// Shows a stored photo, or a category icon when there is none.
class ItemPhoto extends ConsumerWidget {
  const ItemPhoto({super.key, this.photoId, this.category, this.size, this.fit = BoxFit.cover, this.radius = 12});
  final String? photoId;
  final ItemCategory? category;
  final double? size;
  final BoxFit fit;
  final double radius;

  factory ItemPhoto.forItem(WardrobeItem item, {double? size, double radius = 12}) => ItemPhoto(
        photoId: item.photoIds.isEmpty ? null : item.photoIds.first,
        category: item.category,
        size: size,
        radius: radius,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = photoId == null ? null : ref.read(localStoreProvider).photo(photoId!);
    final scheme = Theme.of(context).colorScheme;
    final child = bytes != null
        ? Image.memory(bytes, fit: fit, width: size, height: size, gaplessPlayback: true)
        : Container(
            width: size,
            height: size,
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(categoryIcon(category), color: scheme.onSurfaceVariant, size: (size ?? 64) * 0.4),
          );
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
  }
}

IconData categoryIcon(ItemCategory? c) => switch (c) {
      ItemCategory.top => Icons.checkroom,
      ItemCategory.bottom => Icons.straighten,
      ItemCategory.onePiece => Icons.woman,
      ItemCategory.outerwear => Icons.dry_cleaning,
      ItemCategory.shoes => Icons.directions_walk,
      ItemCategory.bag => Icons.shopping_bag,
      ItemCategory.accessory => Icons.watch,
      ItemCategory.swimwear => Icons.pool,
      ItemCategory.sleepwear => Icons.bedtime,
      null => Icons.checkroom,
    };

class ColourDot extends StatelessWidget {
  const ColourDot(this.name, {super.key, this.size = 14});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = colourByName(name);
    return Tooltip(
      message: name,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: c?.color ?? Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(title, style: t.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(message!, style: t.bodyMedium, textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

void showSnack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Limits page content width on desktop.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child, this.maxWidth = 1100});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
