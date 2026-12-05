/// When in the day the outfit will be worn.
enum DayPart { morning, afternoon, evening, allDay }

/// Where the outfit will be worn.
enum Setting { indoor, outdoor, both }

/// Event types the recommender understands, with their typical formality range.
enum EventType {
  casual('Casual', 1, 3),
  work('Work', 3, 4),
  interview('Interview', 4, 5),
  lunch('Lunch', 2, 4),
  dinner('Dinner', 3, 4),
  date('Date', 3, 4),
  party('Party', 3, 4),
  wedding('Wedding', 4, 5),
  funeral('Funeral', 4, 5),
  picnic('Picnic', 1, 3),
  walk('Walk', 1, 2),
  run('Run', 1, 1),
  gym('Gym', 1, 1),
  beach('Beach', 1, 2),
  travel('Travel', 1, 3);

  const EventType(this.label, this.minFormality, this.maxFormality);
  final String label;
  final int minFormality;
  final int maxFormality;

  /// Events where activewear is expected rather than just allowed.
  bool get isSport => this == EventType.run || this == EventType.gym;

  /// Events where activewear is acceptable.
  bool get allowsActivewear => isSport || this == EventType.walk || this == EventType.beach;
}

/// Everything the user told us about the occasion an outfit is for.
class OutfitContext {
  const OutfitContext({
    this.event = EventType.casual,
    this.date,
    this.dayPart = DayPart.allDay,
    this.setting = Setting.both,
    this.temperatureC,
    this.rain,
    this.location,
    this.activity,
    this.dressCode,
    this.rawQuery,
  });

  final EventType event;
  final DateTime? date;
  final DayPart dayPart;
  final Setting setting;
  final double? temperatureC;

  /// null = unknown.
  final bool? rain;
  final String? location;
  final String? activity;
  final String? dressCode;
  final String? rawQuery;

  OutfitContext copyWith({
    EventType? event,
    DateTime? date,
    DayPart? dayPart,
    Setting? setting,
    double? temperatureC,
    bool? rain,
    String? location,
    String? activity,
    String? dressCode,
    bool clearTemperature = false,
    bool clearRain = false,
    bool clearDate = false,
  }) =>
      OutfitContext(
        event: event ?? this.event,
        date: clearDate ? null : (date ?? this.date),
        dayPart: dayPart ?? this.dayPart,
        setting: setting ?? this.setting,
        temperatureC: clearTemperature ? null : (temperatureC ?? this.temperatureC),
        rain: clearRain ? null : (rain ?? this.rain),
        location: location ?? this.location,
        activity: activity ?? this.activity,
        dressCode: dressCode ?? this.dressCode,
        rawQuery: rawQuery,
      );

  Map<String, dynamic> toJson() => {
        'event': event.name,
        'date': date?.toIso8601String(),
        'dayPart': dayPart.name,
        'setting': setting.name,
        'temperatureC': temperatureC,
        'rain': rain,
        'location': location,
        'activity': activity,
        'dressCode': dressCode,
        'rawQuery': rawQuery,
      };

  factory OutfitContext.fromJson(Map<String, dynamic> j) => OutfitContext(
        event: EventType.values.byName((j['event'] as String?) ?? 'casual'),
        date: j['date'] == null ? null : DateTime.tryParse(j['date'] as String),
        dayPart: DayPart.values.byName((j['dayPart'] as String?) ?? 'allDay'),
        setting: Setting.values.byName((j['setting'] as String?) ?? 'both'),
        temperatureC: (j['temperatureC'] as num?)?.toDouble(),
        rain: j['rain'] as bool?,
        location: j['location'] as String?,
        activity: j['activity'] as String?,
        dressCode: j['dressCode'] as String?,
        rawQuery: j['rawQuery'] as String?,
      );
}
