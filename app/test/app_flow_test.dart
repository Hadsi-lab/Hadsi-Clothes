import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wearwise/app.dart';
import 'package:wearwise/data/local_store.dart';
import 'package:wearwise/data/repositories.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/wardrobe_item.dart';

Future<void> seed(LocalStore store) async {
  final items = [
    WardrobeItem(id: 't', name: 'White tee', category: ItemCategory.top, colours: ['white'], formality: 2),
    WardrobeItem(id: 'b', name: 'Navy chinos', category: ItemCategory.bottom, colours: ['navy'], formality: 3),
  ];
  for (final i in items) {
    await store.put(Collection.items, i.id, i.toJson());
  }
}

void main() {
  testWidgets('guest sign-in, ask for an outfit, add missing shoes to the shopping list', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = MemoryLocalStore();
    await seed(store);
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: const WearwiseApp(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsOneWidget);
    await tester.tap(find.text('Continue without an account'));
    await tester.pumpAndSettle();

    // New users are offered to set up their profile first; they can do it later.
    expect(find.text('See every outfit on you'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    expect(find.text('What are you dressing for?'), findsOneWidget);
    expect(find.text('See outfits on you'), findsOneWidget, reason: 'a reminder stays on the home screen');
    await tester.tap(find.textContaining('Picnic on Saturday afternoon'));
    await tester.pumpAndSettle();

    // Parsed details and a suggestion built from the two items.
    expect(find.text('Create outfit'), findsOneWidget);
    expect(find.text('Temperature: 20°C'), findsOneWidget);
    expect(find.text('White tee'), findsWidgets);
    expect(find.text('Navy chinos'), findsWidgets);

    // No shoes in the wardrobe, so the outfit asks for some.
    expect(find.text('To complete this look'), findsWidgets);
    await tester.tap(find.text('Add to list').first);
    await tester.pumpAndSettle();
    expect(store.all(Collection.shopping), hasLength(1));
    expect(store.all(Collection.outfits), hasLength(1), reason: 'outfit saved so the list entry links to it');

    final wanted = store.all(Collection.shopping).values.single['description'] as String;
    expect(wanted, isNot(contains('Everyday shoes')), reason: 'a specific shoe idea, not a generic need');
    await tester.tap(find.text('Shop').last);
    await tester.pumpAndSettle();
    expect(find.text(wanted), findsOneWidget);
  });
}
