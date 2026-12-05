import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/outfit.dart';
import '../models/outfit_context.dart';
import 'ai/ai_provider.dart';
import 'recommender.dart';
import 'shop/store_directory.dart';

final aiProvider = Provider<AiProvider>((ref) => const RuleBasedAi());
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
