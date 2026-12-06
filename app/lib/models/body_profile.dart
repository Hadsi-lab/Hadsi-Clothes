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

/// The user's own profile: the clothes to suggest and the photos used to show
/// outfits on them. Stored with the wardrobe in their Drive / OneDrive.
class BodyProfile {
  BodyProfile({
    this.style = StyleAudience.any,
    this.photos = const [],
    this.heightCm,
    this.tryOnConsentAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  static const id = 'me';
  static const maxPhotos = 8;

  final StyleAudience style;
  final List<ProfilePhoto> photos;
  final int? heightCm;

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
    DateTime? tryOnConsentAt,
    bool withdrawConsent = false,
  }) => BodyProfile(
    style: style ?? this.style,
    photos: photos ?? this.photos,
    heightCm: clearHeight ? null : (heightCm ?? this.heightCm),
    tryOnConsentAt: withdrawConsent ? null : (tryOnConsentAt ?? this.tryOnConsentAt),
    updatedAt: DateTime.now().toUtc(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'style': style.name,
    'photos': photos.map((p) => p.toJson()).toList(),
    'heightCm': heightCm,
    'tryOnConsentAt': tryOnConsentAt?.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory BodyProfile.fromJson(Map<String, dynamic> j) => BodyProfile(
    style: StyleAudience.values.asNameMap()[j['style']] ?? StyleAudience.any,
    photos: [
      for (final p in (j['photos'] as List? ?? const [])) ProfilePhoto.fromJson(Map<String, dynamic>.from(p as Map)),
    ],
    heightCm: (j['heightCm'] as num?)?.toInt(),
    tryOnConsentAt: DateTime.tryParse(j['tryOnConsentAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
  );
}
