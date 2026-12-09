import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_store.dart';
import '../data/repositories.dart';

/// Whether this device has shown the welcome screen, and whether the user
/// hid the "set up your profile" reminder. Kept on the device only.
class OnboardingState {
  const OnboardingState({this.welcomed = false, this.reminderHidden = false});
  final bool welcomed;
  final bool reminderHidden;
}

class OnboardingNotifier extends Notifier<OnboardingState> {
  static const _key = 'onboarding';
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  OnboardingState build() {
    final doc = _store.get(Collection.settings, _key) ?? const {};
    return OnboardingState(welcomed: doc['welcomed'] == true, reminderHidden: doc['reminderHidden'] == true);
  }

  Future<void> markWelcomed() => _save(OnboardingState(welcomed: true, reminderHidden: state.reminderHidden));
  Future<void> hideReminder() => _save(const OnboardingState(welcomed: true, reminderHidden: true));

  Future<void> _save(OnboardingState s) async {
    state = s;
    await _store.rawPut(Collection.settings, _key, {'welcomed': s.welcomed, 'reminderHidden': s.reminderHidden});
  }
}

final onboardingProvider = NotifierProvider<OnboardingNotifier, OnboardingState>(OnboardingNotifier.new);
