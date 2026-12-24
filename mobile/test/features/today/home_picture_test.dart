import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 24, 14);

DoseProjection dose(
  String id, {
  required Duration ago,
  String status = 'pending',
  String? medicine,
  String member = 'amma',
  DateTime? snoozedUntil,
}) {
  final at = now.subtract(ago);
  return DoseProjection(
    id: id,
    scheduleId: 's-$id',
    familyMemberId: member,
    familyMemberName: member,
    memberMedicationId: medicine ?? 'm-$id',
    medicationName: medicine ?? id,
    scheduledAt: at,
    scheduledLocalDate: '2026-12-24',
    scheduledLocalTime: '20:00',
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'Tablet',
    status: status,
    snoozedUntil: snoozedUntil,
    effectiveReminderAt: snoozedUntil ?? at,
  );
}

PersonDay day(
  List<DoseProjection> doses, {
  String member = 'amma',
  Map<String, String> answers = const {},
}) => PersonDay(
  TodayMemberGroup(
    memberId: member,
    name: member,
    relationship: 'mother',
    localDate: '2026-12-24',
    timezone: 'Asia/Dhaka',
    takenCount: 0,
    totalCount: doses.length,
    doses: doses,
  ),
  now: now,
  answers: answers,
);

List<String> ids(List<DoseProjection> doses) => [for (final d in doses) d.id];

void main() {
  test('a dose is due for one hour, then becomes a question', () {
    final person = day([
      dose('now', ago: Duration.zero),
      dose('hour', ago: const Duration(minutes: 60)),
      dose('old', ago: const Duration(minutes: 61)),
      dose('hours', ago: const Duration(hours: 9)),
    ]);
    expect(ids(person.due), unorderedEquals(['now', 'hour']));
    expect(ids(person.late_), ['hours', 'old']);
  });

  test('a phone that still says "upcoming" judges the time itself', () {
    final person = day([
      dose('a', ago: const Duration(hours: 3), status: 'upcoming'),
      dose('b', ago: const Duration(minutes: 5), status: 'upcoming'),
      dose('c', ago: const Duration(minutes: -5), status: 'upcoming'),
    ]);
    expect(ids(person.late_), ['a']);
    expect(ids(person.due), ['b']);
    expect(ids(person.later), ['c']);
  });

  test('a dose whose time has not come is never offered, whatever it says', () {
    final person = day([dose('later', ago: const Duration(hours: -6))]);
    expect(person.due, isEmpty);
    expect(ids(person.later), ['later']);
  });

  test('two open doses of one medicine are never both offered as now', () {
    final person = day([
      dose('early', ago: const Duration(minutes: 50), medicine: 'Napa'),
      dose('latest', ago: const Duration(minutes: 2), medicine: 'Napa'),
      dose('other', ago: const Duration(minutes: 2), medicine: 'Seclo'),
    ]);
    expect(ids(person.due), unorderedEquals(['latest', 'other']));
    expect(ids(person.late_), ['early']);
  });

  test('a snoozed dose waits, then counts from its new time', () {
    final waiting = dose(
      'a',
      ago: const Duration(hours: 2),
      snoozedUntil: now.add(const Duration(minutes: 5)),
    );
    final back = dose(
      'b',
      ago: const Duration(hours: 2),
      snoozedUntil: now.subtract(const Duration(minutes: 5)),
    );
    expect(ids(day([waiting]).later), ['a']);
    expect(ids(day([back]).due), ['b']);
  });

  test('an answer shows at once, before the server has it', () {
    final doses = [dose('a', ago: Duration.zero)];
    expect(ids(day(doses, answers: {'a': 'taken'}).taken), ['a']);
    expect(ids(day(doses, answers: {'a': 'skipped'}).missed), ['a']);
  });

  group('home shows one thing at a time', () {
    final due = day([
      dose('d', ago: Duration.zero, member: 'abba'),
    ], member: 'abba');
    final late = day([
      dose('l2', ago: const Duration(hours: 4)),
      dose('l1', ago: const Duration(hours: 8)),
    ]);

    test('due comes before an old question, whoever is first', () {
      final picture = HomePicture.of([late, due]);
      expect(picture.moment, HomeMoment.due);
      expect(picture.person, due);
    });

    test('the oldest question is asked first', () {
      final picture = HomePicture.of([late]);
      expect(picture.moment, HomeMoment.late);
      expect(picture.lateDose!.id, 'l1');
    });

    test('calm when every dose has an answer, and it knows of a miss', () {
      final picture = HomePicture.of([
        day([dose('x', ago: const Duration(hours: 5), status: 'missed')]),
      ]);
      expect(picture.moment, HomeMoment.calm);
      expect(picture.anyMissed, isTrue);
    });

    test('a tapped reminder brings its person to the front', () {
      final amma = day([dose('a', ago: Duration.zero)]);
      expect(HomePicture.of([amma, due]).person, amma);
      expect(HomePicture.of([amma, due], focusDoseId: 'd').person, due);
      expect(HomePicture.of([amma, due], focusDoseId: 'gone').person, amma);
    });
  });

  test(
    'coming up merges sources, groups by person and time, soonest first',
    () {
      final soon = dose(
        'a',
        ago: const Duration(hours: -1),
        status: 'upcoming',
      );
      final same = dose(
        'b',
        ago: const Duration(hours: -1),
        status: 'upcoming',
      );
      final other = dose(
        'c',
        ago: const Duration(hours: -1),
        status: 'upcoming',
        member: 'abba',
      );
      final tomorrow = dose(
        'd',
        ago: const Duration(hours: -20),
        status: 'upcoming',
      );
      final past = dose('e', ago: const Duration(hours: 1));
      final next = upcomingDoses([
        tomorrow,
        soon,
        same,
        soon,
        other,
        past,
      ], now: now);
      expect(next.map((group) => ids(group.doses)), [
        ['a', 'b'],
        ['c'],
        ['d'],
      ]);
    },
  );
}
