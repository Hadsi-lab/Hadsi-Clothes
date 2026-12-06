import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/outfit.dart';
import '../models/outfit_context.dart';
import 'ai/ai_provider.dart';
import 'ai/backend_ai.dart';
import 'api_config.dart';
import 'auth/auth_service.dart';
import 'recommender.dart';
import 'shop/store_directory.dart';

/// Photo tagging and Show on me go through the Wearwise server when there is one
/// (see [wearwiseApiUrl]); otherwise everything runs on the device.
final aiProvider = Provider<AiProvider>((ref) {
  final url = wearwiseApiUrl;
  if (url == null) return const RuleBasedAi();
  return BackendAi(
    baseUrl: url,
    credentials: ({bool forceRefresh = false}) async {
      final auth = ref.read(authProvider);
      if (!auth.isCloud) return null;
      final account = await ref.read(authProvider.notifier).account();
      if (account == null) return null;
      final token = await account.accessToken(forceRefresh: forceRefresh);
      return (token: token, provider: auth.provider.name);
    },
  );
});
final recommenderProvider = Provider<Recommender>((ref) => const Recommender());
final storeDirectoryProvider = Provider<StoreDirectory>((ref) => const DemoStoreDirectory());

/// The context and results of the latest outfit request.
class OutfitRequestState {
  const OutfitRequestState({this.context = const OutfitContext(), this.results = const []});
  final OutfitContext context;
  final List<Outfit> results;
}

class OutfitRequestNotifier extends Notifier<OutfitRequestState> {
  @override
  OutfitRequestState build() => const OutfitRequestState();

  void setContext(OutfitContext ctx) => state = OutfitRequestState(context: ctx, results: state.results);

  void setResults(List<Outfit> results) => state = OutfitRequestState(context: state.context, results: results);

  void replaceResult(Outfit outfit) => state = OutfitRequestState(
        context: state.context,
        results: [for (final o in state.results) o.id == outfit.id ? outfit : o],
      );
}

final outfitRequestProvider =
    NotifierProvider<OutfitRequestNotifier, OutfitRequestState>(OutfitRequestNotifier.new);
