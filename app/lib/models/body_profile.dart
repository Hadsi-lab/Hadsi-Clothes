import '../services/ideas/idea_catalogue.dart';

/// What a profile photo shows. Try-on works best with both.
enum ProfilePhotoKind {
  face('Face'),
  body('Full body');

  const ProfilePhotoKind(this.label);
  final String label;
}

class ProfilePhoto {
  const ProfilePhoto({required this.id, required this.kind});
  final String id;
  final ProfilePhotoKind kind;

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind.name};

  factory ProfilePhoto.fromJson(Map<String, dynamic> j) =>
      ProfilePhoto(id: j['id'] as String, kind: ProfilePhotoKind.values.byName((j['kind'] as String?) ?? 'body'));
}

/// Body shapes the user can choose from. Used to describe them to the image
/// service and to favour cuts and colour placements that flatter.
enum BodyShape {
  hourglass('Hourglass', 'Shoulders and hips about even, defined waist', (0.78, 0.5, 0.8)),
  pear('Pear', 'Hips wider than shoulders', (0.6, 0.5, 0.86)),
  invertedTriangle('Inverted triangle', 'Shoulders wider than hips', (0.92, 0.58, 0.6)),
  rectangle('Rectangle', 'Shoulders, waist and hips about even', (0.72, 0.66, 0.72)),
  apple('Apple', 'Fuller around the middle, slimmer legs', (0.74, 0.88, 0.72));

  const BodyShape(this.label, this.description, this.widths);
  final String label;
  final String description;

  /// Relative widths of shoulders, waist and hips, for drawing the outline.
  final (double, double, double) widths;
}

/// The user's own profile: the clothes to suggest and the photos used to show
/// outfits on them. Stored with the wardrobe in their Drive / OneDrive.
class BodyProfile {
  BodyProfile({
    this.style = StyleAudience.any,
    this.photos = const [],
    this.heightCm,
    this.weightKg,
    this.shape,
    this.tryOnConsentAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  static const id = 'me';
  static const maxPhotos = 8;

  final StyleAudience style;
  final List<ProfilePhoto> photos;
  final int? heightCm;
  final int? weightKg;
  final BodyShape? shape;

  /// When the user agreed that their photos may be sent for try-on images.
  final DateTime? tryOnConsentAt;
  final DateTime updatedAt;

  bool get consented => tryOnConsentAt != null;
  List<ProfilePhoto> of(ProfilePhotoKind k) => photos.where((p) => p.kind == k).toList();

  /// Try-on needs consent, at least one face photo and one full-body photo.
  bool get readyForTryOn => consented && of(ProfilePhotoKind.face).isNotEmpty && of(ProfilePhotoKind.body).isNotEmpty;

  BodyProfile copyWith({
    StyleAudience? style,
    List<ProfilePhoto>? photos,
    int? heightCm,
    bool clearHeight = false,
    int? weightKg,
    bool clearWeight = false,
    BodyShape? shape,
    bool clearShape = false,
    DateTime? tryOnConsentAt,
    bool withdrawConsent = false,
  }) => BodyProfile(
    style: style ?? this.style,
    photos: photos ?? this.photos,
    heightCm: clearHeight ? null : (heightCm ?? this.heightCm),
    weightKg: clearWeight ? null : (weightKg ?? this.weightKg),
    shape: clearShape ? null : (shape ?? this.shape),
    tryOnConsentAt: withdrawConsent ? null : (tryOnConsentAt ?? this.tryOnConsentAt),
    updatedAt: DateTime.now().toUtc(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'style': style.name,
    'photos': photos.map((p) => p.toJson()).toList(),
    'heightCm': heightCm,
    'weightKg': weightKg,
    'shape': shape?.name,
    'tryOnConsentAt': tryOnConsentAt?.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory BodyProfile.fromJson(Map<String, dynamic> j) => BodyProfile(
    style: StyleAudience.values.asNameMap()[j['style']] ?? StyleAudience.any,
    photos: [
      for (final p in (j['photos'] as List? ?? const [])) ProfilePhoto.fromJson(Map<String, dynamic>.from(p as Map)),
    ],
    heightCm: (j['heightCm'] as num?)?.toInt(),
    weightKg: (j['weightKg'] as num?)?.toInt(),
    shape: BodyShape.values.asNameMap()[j['shape']],
    tryOnConsentAt: DateTime.tryParse(j['tryOnConsentAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
  );
}
