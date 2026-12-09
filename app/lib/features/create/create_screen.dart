import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/catalog.dart';
import '../../models/outfit.dart';
import '../../models/outfit_context.dart';
import '../../services/ideas/idea_catalogue.dart';
import '../../services/providers.dart';
import '../../services/recommender.dart';
import '../../widgets/common.dart';
import '../../widgets/outfit_card.dart';

/// Describe the occasion (in words or with the form) and get outfit suggestions.
class CreateScreen extends ConsumerStatefulWidget {
  const CreateScreen({super.key, this.initialQuery, this.withItemId});
  final String? initialQuery;
  final String? withItemId;

  @override
  ConsumerState<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends ConsumerState<CreateScreen> {
  final _query = TextEditingController();
  final _location = TextEditingController();
  late OutfitContext _ctx;
  final Map<OutfitSlot, String> _locked = {};
  final _firstResult = GlobalKey();
  late OutfitMode _mode = ref.read(wardrobeProvider).isEmpty ? OutfitMode.allNew : OutfitMode.mine;

  @override
  void initState() {
    super.initState();
    _ctx = ref.read(outfitRequestProvider).context;
    _query.text = _ctx.rawQuery ?? '';
    _location.text = _ctx.location ?? '';

    final withId = widget.withItemId;
    if (withId != null) {
      final item = ref.read(wardrobeProvider.notifier).byId(withId);
      if (item != null) {
        final slot = OutfitSlot.values.firstWhere((s) => s.categories.contains(item.category));
        _locked[slot] = item.id;
      }
    }
    final q = widget.initialQuery;
    if (q != null && q.isNotEmpty) {
      _query.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) => _parseAndSuggest());
    } else if (_locked.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _suggest());
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _parseAndSuggest() async {
    final text = _query.text.trim();
    if (text.isNotEmpty) {
      final parsed = await ref.read(aiProvider).parseRequest(text);
      setState(() {
        _ctx = parsed.copyWith(location: _location.text.trim().isEmpty ? null : _location.text.trim());
      });
    }
    _suggest();
  }

  void _suggest() {
    final ctx = _ctx.copyWith(location: _location.text.trim().isEmpty ? null : _location.text.trim());
    final notifier = ref.read(outfitRequestProvider.notifier)..setContext(ctx);
    final results = ref.read(recommenderProvider).suggest(
          ref.read(wardrobeProvider),
          ctx,
          history: ref.read(outfitsProvider),
          locked: _locked,
          ideas: ideaItems(ref.read(profileProvider).style),
          mode: _mode,
          shape: ref.read(profileProvider).shape,
          idGen: newId,
        );
    notifier.setResults(results);
    // On phones the results are below the form: bring the first one into view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _firstResult.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  Future<void> _onOutfitChanged(Outfit o) async {
    ref.read(outfitRequestProvider.notifier).replaceResult(o);
    final saved = ref.read(outfitsProvider.notifier);
    if (o.saved) {
      await saved.save(o);
    } else if (saved.byId(o.id) != null) {
      await saved.remove(o.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(outfitRequestProvider).results;
    final wardrobeEmpty = ref.watch(wardrobeProvider).isEmpty;

    final form = _RequestForm(
      query: _query,
      location: _location,
      ctx: _ctx,
      locked: _locked,
      onCtx: (c) => setState(() => _ctx = c),
      onUnlock: (s) => setState(() => _locked.remove(s)),
      onUnderstand: _parseAndSuggest,
      mode: _mode,
      onMode: (m) {
        setState(() => _mode = m);
        if (ref.read(outfitRequestProvider).results.isNotEmpty) _suggest();
      },
      onSuggest: _suggest,
    );

    final list = results.isEmpty
        ? EmptyState(
            icon: Icons.auto_awesome,
            title: 'Describe the occasion',
            message: wardrobeEmpty
                ? 'Your wardrobe is empty, so you\'ll get complete outfits to shop. Add clothes to get outfits from what you own.'
                : 'e.g. "Picnic on Saturday afternoon, indoors, 20 degrees, no rain"',
          )
        : ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: results.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (_, i) => OutfitCard(
              key: i == 0 ? _firstResult : null,
              outfit: results[i],
              onChanged: _onOutfitChanged,
            ),
          );

    return Scaffold(
      appBar: AppBar(title: const Text('Create outfit')),
      body: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth >= 900) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 420, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: form)),
            const VerticalDivider(width: 1),
            Expanded(child: list),
          ]);
        }
        return CustomScrollView(slivers: [
          SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverToBoxAdapter(child: form)),
          if (results.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: list)
          else
            SliverList.separated(
              itemCount: results.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) => Padding(
                key: i == 0 ? _firstResult : null,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: OutfitCard(outfit: results[i], onChanged: _onOutfitChanged),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ]);
      }),
    );
  }
}

class _RequestForm extends ConsumerWidget {
  const _RequestForm({
    required this.query,
    required this.location,
    required this.ctx,
    required this.locked,
    required this.onCtx,
    required this.onUnlock,
    required this.onUnderstand,
    required this.mode,
    required this.onMode,
    required this.onSuggest,
  });

  final TextEditingController query;
  final TextEditingController location;
  final OutfitContext ctx;
  final Map<OutfitSlot, String> locked;
  final ValueChanged<OutfitContext> onCtx;
  final ValueChanged<OutfitSlot> onUnlock;
  final VoidCallback onUnderstand;
  final OutfitMode mode;
  final ValueChanged<OutfitMode> onMode;
  final VoidCallback onSuggest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final dateLabel = ctx.date == null ? 'Any day' : DateFormat('EEE d MMM').format(ctx.date!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: query,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => onUnderstand(),
          decoration: InputDecoration(
            labelText: 'Describe the occasion',
            hintText: 'Picnic on Saturday afternoon, indoors, 20 degrees, no rain',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(icon: const Icon(Icons.auto_awesome), onPressed: onUnderstand),
          ),
        ),
        const SizedBox(height: 16),
        Text('Details (edit anything)', style: t.titleSmall),
        const SizedBox(height: 8),
        DropdownButtonFormField<EventType>(
          initialValue: ctx.event,
          key: ValueKey(ctx.event),
          decoration: const InputDecoration(labelText: 'Occasion', border: OutlineInputBorder()),
          items: [for (final e in EventType.values) DropdownMenuItem(value: e, child: Text(e.label))],
          onChanged: (e) => onCtx(ctx.copyWith(event: e)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text(dateLabel),
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 365)),
                  initialDate: ctx.date ?? now,
                );
                onCtx(d == null ? ctx.copyWith(clearDate: true) : ctx.copyWith(date: d));
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: location,
              decoration: const InputDecoration(labelText: 'Location', isDense: true, border: OutlineInputBorder()),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<DayPart>(
          segments: const [
            ButtonSegment(value: DayPart.morning, label: Text('Morning')),
            ButtonSegment(value: DayPart.afternoon, label: Text('Afternoon')),
            ButtonSegment(value: DayPart.evening, label: Text('Evening')),
            ButtonSegment(value: DayPart.allDay, label: Text('All day')),
          ],
          selected: {ctx.dayPart},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onCtx(ctx.copyWith(dayPart: s.first)),
        ),
        const SizedBox(height: 12),
        SegmentedButton<Setting>(
          segments: const [
            ButtonSegment(value: Setting.indoor, label: Text('Indoors'), icon: Icon(Icons.house_outlined)),
            ButtonSegment(value: Setting.outdoor, label: Text('Outdoors'), icon: Icon(Icons.park_outlined)),
            ButtonSegment(value: Setting.both, label: Text('Both')),
          ],
          selected: {ctx.setting},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onCtx(ctx.copyWith(setting: s.first)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          const Icon(Icons.thermostat),
          const SizedBox(width: 8),
          Text(ctx.temperatureC == null ? 'Temperature: not set' : 'Temperature: ${ctx.temperatureC!.round()}°C'),
          const Spacer(),
          Switch(
            value: ctx.temperatureC != null,
            onChanged: (on) =>
                onCtx(on ? ctx.copyWith(temperatureC: 20) : ctx.copyWith(clearTemperature: true)),
          ),
        ]),
        if (ctx.temperatureC != null)
          Slider(
            value: ctx.temperatureC!.clamp(-5, 45),
            min: -5,
            max: 45,
            divisions: 50,
            label: '${ctx.temperatureC!.round()}°C',
            onChanged: (v) => onCtx(ctx.copyWith(temperatureC: v.roundToDouble())),
          ),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'unknown', label: Text('Rain: unsure')),
            ButtonSegment(value: 'rain', label: Text('Rain'), icon: Icon(Icons.umbrella)),
            ButtonSegment(value: 'dry', label: Text('No rain'), icon: Icon(Icons.wb_sunny_outlined)),
          ],
          selected: {ctx.rain == null ? 'unknown' : (ctx.rain! ? 'rain' : 'dry')},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onCtx(switch (s.first) {
            'rain' => ctx.copyWith(rain: true),
            'dry' => ctx.copyWith(rain: false),
            _ => ctx.copyWith(clearRain: true),
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Automatic forecasts for the date and location are coming next.', style: t.bodySmall),
        ),
        if (ctx.activity != null || ctx.dressCode != null) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (ctx.activity != null) Chip(label: Text('Activity: ${ctx.activity}')),
            if (ctx.dressCode != null) Chip(label: Text('Dress code: ${ctx.dressCode}')),
          ]),
        ],
        if (locked.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Keeping', style: t.titleSmall),
          Wrap(spacing: 8, children: [
            for (final e in locked.entries)
              InputChip(
                avatar: const Icon(Icons.lock, size: 16),
                label: Text(ref.read(wardrobeProvider.notifier).byId(e.value)?.name ?? e.key.label),
                onDeleted: () => onUnlock(e.key),
              ),
          ]),
        ],
        const SizedBox(height: 16),
        Text('Use pieces from', style: t.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<OutfitMode>(
          segments: [
            for (final m in OutfitMode.values)
              ButtonSegment(
                value: m,
                label: Text(m.label),
                icon: Icon(switch (m) {
                  OutfitMode.mine => Icons.checkroom,
                  OutfitMode.mix => Icons.join_inner,
                  OutfitMode.allNew => Icons.shopping_bag_outlined,
                }),
              ),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onMode(s.first),
        ),
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(mode.description, style: t.bodySmall)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onSuggest,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Suggest outfits'),
        ),
      ],
    );
  }
}
