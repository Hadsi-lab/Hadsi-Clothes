import 'package:flutter_test/flutter_test.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/services/request_parser.dart';

void main() {
  const parser = RequestParser();
  // Wednesday 2 Dec 2026.
  final now = DateTime(2026, 12, 2, 9);

  test('parses the picnic example', () {
    final c = parser.parse('Picnic on Saturday afternoon, indoors, 20 degrees, no rain forecast', now: now);
    expect(c.event, EventType.picnic);
    expect(c.date, DateTime(2026, 12, 5));
    expect(c.dayPart, DayPart.afternoon);
    expect(c.setting, Setting.indoor);
    expect(c.temperatureC, 20);
    expect(c.rain, isFalse);
  });

  test('picks specific events over general words', () {
    expect(parser.parse('picnic lunch', now: now).event, EventType.picnic);
    expect(parser.parse('wedding party', now: now).event, EventType.wedding);
    expect(parser.parse('workout at the gym', now: now).event, EventType.gym);
    expect(parser.parse('going for a run', now: now).event, EventType.run);
    expect(parser.parse('something nice', now: now).event, EventType.casual);
  });

  test('dates', () {
    expect(parser.parse('dinner tonight', now: now).date, DateTime(2026, 12, 2));
    expect(parser.parse('dinner tonight', now: now).dayPart, DayPart.evening);
    expect(parser.parse('work tomorrow', now: now).date, DateTime(2026, 12, 3));
    expect(parser.parse('lunch on wednesday', now: now).date, DateTime(2026, 12, 2));
    expect(parser.parse('lunch on monday', now: now).date, DateTime(2026, 12, 7));
    expect(parser.parse('party this weekend', now: now).date, DateTime(2026, 12, 5));
    expect(parser.parse('lunch next wednesday', now: now).date, DateTime(2026, 12, 9));
  });

  test('weather and setting', () {
    expect(parser.parse('walk, 18°C, rain', now: now).temperatureC, 18);
    expect(parser.parse('walk, 18°C, rain', now: now).rain, isTrue);
    expect(parser.parse('beach 31c sunny', now: now).temperatureC, 31);
    expect(parser.parse('beach 31c sunny', now: now).rain, isFalse);
    expect(parser.parse('ceremony outside then reception inside', now: now).setting, Setting.both);
    expect(parser.parse('garden party', now: now).setting, Setting.outdoor);
    expect(parser.parse('lunch', now: now).rain, isNull);
  });

  test('dress code and activity', () {
    final c = parser.parse('semi-formal wedding, dancing all night', now: now);
    expect(c.dressCode, 'semi-formal');
    expect(c.activity, 'dancing');
  });
}
