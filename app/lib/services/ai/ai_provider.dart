import 'dart:typed_data';

import '../../models/catalog.dart';
import '../../models/outfit_context.dart';
import '../request_parser.dart';

/// Tags suggested for a newly photographed item.
class ItemTags {
  const ItemTags({this.name, this.category, this.colours = const [], this.pattern, this.brand, this.formality});
  final String? name;
  final ItemCategory? category;
  final List<String> colours;
  final ItemPattern? pattern;
  final String? brand;
  final int? formality;
}

/// The AI features Wearwise needs. Any model provider can implement this
/// (Anthropic, OpenAI, Google, on-device models) behind the backend API.
abstract class AiProvider {
  String get name;

  /// Turn a plain-language request into a structured context.
  Future<OutfitContext> parseRequest(String text, {DateTime? now});

  /// Suggest tags from item photos. Returns null when the provider can't.
  Future<ItemTags?> tagItem(List<Uint8List> photos);
}

/// Default provider: no network, rule-based parsing, no photo tagging.
class RuleBasedAi implements AiProvider {
  const RuleBasedAi();

  @override
  String get name => 'Built-in rules';

  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) async =>
      const RequestParser().parse(text, now: now);

  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async => null;
}
