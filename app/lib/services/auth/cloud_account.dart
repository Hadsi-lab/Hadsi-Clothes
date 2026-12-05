import 'package:flutter/foundation.dart';

import '../sync/remote_drive.dart';

/// OAuth client settings, passed at build time with --dart-define.
/// These are public identifiers, not secrets. See app/README.md.
class AuthConfig {
  /// Google "Web application" client ID. Used on the web, and as the
  /// server client ID on Android and iOS.
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Google "iOS" client ID.
  static const googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

  /// Microsoft Entra application (client) ID.
  static const microsoftClientId = String.fromEnvironment('MS_CLIENT_ID');

  /// `common` = personal and work/school accounts; `consumers` = personal only.
  static const microsoftTenant = String.fromEnvironment('MS_TENANT', defaultValue: 'common');

  /// Custom URL scheme for Microsoft sign-in redirects on iOS and Android.
  static const appScheme = 'au.wearwise.app';

  static bool get googleConfigured => switch (defaultTargetPlatform) {
        _ when kIsWeb => googleWebClientId.isNotEmpty,
        TargetPlatform.iOS => googleIosClientId.isNotEmpty,
        _ => googleWebClientId.isNotEmpty,
      };

  static bool get microsoftConfigured => microsoftClientId.isNotEmpty;
}

/// A signed-in Google or Microsoft account that can reach its cloud folder.
abstract class CloudAccount {
  String get email;
  String? get displayName;

  /// A valid access token. With [interactive] the user may be shown a sign-in
  /// window; without it, throws [ReauthRequired] if that would be needed.
  Future<String> accessToken({bool forceRefresh = false, bool interactive = false});

  RemoteDrive drive();

  Future<void> signOut();
}

/// Sign-in was cancelled or failed.
class SignInFailed implements Exception {
  const SignInFailed(this.message);
  final String message;

  @override
  String toString() => message;
}
