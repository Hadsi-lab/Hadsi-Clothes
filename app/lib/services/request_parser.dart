import '../models/outfit_context.dart';

/// Turns a plain-language request such as
/// "picnic on Saturday afternoon, indoors, 20 degrees, no rain"
/// into an [OutfitContext].
///
/// Rule-based for now; an AI provider can replace it later
/// (see [AiProvider.parseRequest]).
class RequestParser {
  const RequestParser();

  // Checked in order: more specific occasions first.
  static const Map<EventType, List<String>> _eventWords = {
    EventType.wedding: ['wedding', 'engagement', 'reception'],
    EventType.funeral: ['funeral', 'memorial', 'wake'],
    EventType.interview: ['interview'],
    EventType.picnic: ['picnic', 'bbq', 'barbecue'],
    EventType.beach: ['beach', 'swim', 'pool'],
    EventType.run: ['run', 'running', 'jog', 'jogging'],
    EventType.gym: ['gym', 'workout', 'yoga', 'pilates', 'training'],
    EventType.walk: ['walk', 'hike', 'hiking', 'stroll'],
    EventType.party: ['party', 'birthday', 'club', 'drinks', 'celebration', 'cocktail'],
    EventType.date: ['date', 'anniversary'],
    EventType.dinner: ['dinner', 'restaurant'],
    EventType.lunch: ['lunch', 'brunch', 'cafe', 'coffee'],
    EventType.work: ['work', 'office', 'meeting', 'conference'],
    EventType.travel: ['travel', 'flight', 'airport', 'road trip'],
    EventType.casual: ['casual', 'errands', 'shopping', 'hang out'],
  };

  static const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

  OutfitContext parse(String query, {DateTime? now}) {
    final text = ' ${query.toLowerCase()} ';
    final today = now ?? DateTime.now();

    return OutfitContext(
      event: _event(text),
      date: _date(text, today),
      dayPart: _dayPart(text),
      setting: _setting(text),
      temperatureC: _temperature(text),
      rain: _rain(text),
      activity: _activity(text),
      dressCode: _dressCode(text),
      rawQuery: query.trim(),
    );
  }

  bool _has(String text, String word) => RegExp('\\b${RegExp.escape(word)}\\b').hasMatch(text);

  EventType _event(String text) {
    for (final e in _eventWords.entries) {
      if (e.value.any((w) => _has(text, w))) return e.key;
    }
    return EventType.casual;
  }

  DateTime? _date(String text, DateTime today) {
    final base = DateTime(today.year, today.month, today.day);
    if (_has(text, 'today') || _has(text, 'tonight')) return base;
    if (_has(text, 'tomorrow')) return base.add(const Duration(days: 1));
    if (_has(text, 'weekend')) return _nextWeekday(base, DateTime.saturday);
    for (var i = 0; i < _weekdays.length; i++) {
      if (_has(text, _weekdays[i])) {
        final d = _nextWeekday(base, i + 1);
        // "next Saturday" said on a Saturday means a week away.
        return _has(text, 'next ${_weekdays[i]}') && d == base ? d.add(const Duration(days: 7)) : d;
      }
    }
    return null;
  }

  /// Next occurrence of [weekday], today included.
  DateTime _nextWeekday(DateTime base, int weekday) => base.add(Duration(days: (weekday - base.weekday) % 7));

  DayPart _dayPart(String text) {
    if (['evening', 'night', 'tonight'].any((w) => _has(text, w))) return DayPart.evening;
    if (['afternoon', 'lunch', 'arvo'].any((w) => _has(text, w))) return DayPart.afternoon;
    if (['morning', 'breakfast', 'brunch'].any((w) => _has(text, w))) return DayPart.morning;
    return DayPart.allDay;
  }

  Setting _setting(String text) {
    final indoor = ['indoor', 'indoors', 'inside'].any((w) => _has(text, w));
    final outdoor = ['outdoor', 'outdoors', 'outside', 'garden', 'park'].any((w) => _has(text, w));
    if (indoor && outdoor) return Setting.both;
    if (indoor) return Setting.indoor;
    if (outdoor) return Setting.outdoor;
    return Setting.both;
  }

  double? _temperature(String text) {
    final m = RegExp(r'(-?\d{1,2}(?:\.\d)?)\s*(?:°\s*c?|degrees?|deg\b|c\b)').firstMatch(text);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  bool? _rain(String text) {
    if (RegExp(r'\b(no|without|zero)\s+(rain|showers)\b').hasMatch(text) ||
        ['dry', 'sunny', 'clear'].any((w) => _has(text, w))) {
      return false;
    }
    if (['rain', 'raining', 'rainy', 'showers', 'wet', 'storm', 'storms'].any((w) => _has(text, w))) return true;
    return null;
  }

  String? _activity(String text) {
    if (_has(text, 'dancing') || _has(text, 'dance')) return 'dancing';
    if (RegExp(r'walking a lot|lots of walking|on my feet').hasMatch(text)) return 'lots of walking';
    if (_has(text, 'sitting')) return 'sitting';
    return null;
  }

  String? _dressCode(String text) {
    for (final code in ['black tie', 'cocktail', 'smart casual', 'business casual', 'semi-formal', 'formal']) {
      if (text.contains(code)) return code;
    }
    return null;
  }
}
