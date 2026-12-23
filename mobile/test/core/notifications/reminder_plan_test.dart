import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 24);

DoseProjection _dose(
  String id,
  DateTime at, {
  String member = 'amma',
  String name = 'Napa',
  String? schedule,
  String status = 'upcoming',
  String? meal,
}) => DoseProjection(
  id: id,
  scheduleId: schedule ?? 'schedule-$name-$member',
  familyMemberId: member,
  familyMemberName: member,
  memberMedicationId: 'med',
  medicationName: name,
  scheduledAt: at,
  scheduledLocalDate: '2026-12-24',
  scheduledLocalTime: '08:00',
  timezone: 'Asia/Dhaka',
  quantityText: '1',
  unit: 'tablet',
  mealRelation: meal,
  status: status,
  effectiveReminderAt: at,
);

/// What the server would send at [now] for a routine that never ends.
List<DoseProjection> _feed(
  DateTime now, {
  int members = 1,
  int perDay = 1,
  int everyDays = 1,
}) => [
  for (var member = 0; member < members; member++)
    for (var day = 0; day <= 29; day++)
      if ((now.add(Duration(days: day)).difference(_now).inDays) % everyDays ==
          0)
        for (var slot = 0; slot < perDay; slot++)
          _dose(
            '$member-${now.add(Duration(days: day)).toIso8601String()}-$slot',
            DateTime.utc(now.year, now.month, now.day + day, 2 + slot, member),
            member: 'm$member',
          ),
];

void main() {
  group('one reminder per person and time', () {
    final at = _now.add(const Duration(hours: 2));

    test('medicines due together share one reminder', () {
      final plan = planReminders(
        [
          _dose('a', at),
          _dose('b', at, name: 'Seclo', meal: 'before_food'),
          _dose('c', at, member: 'abba'),
        ],
        now: _now,
        repeatUntilAnswered: false,
      );
      expect(plan.alarms, hasLength(2));
      final amma = plan.alarms.firstWhere((r) => r.doseIds.length == 2);
      expect(amma.title, 'amma · 2 medicines');
      expect(amma.body, '• Napa: 1 tablet\n• Seclo: 1 tablet, before food');
      expect(doseIdsFromPayload(amma.payload), ['a', 'b']);
    });

    test('Bangla words and digits', () {
      final plan = planReminders(
        [_dose('a', at), _dose('b', at, name: 'Seclo', meal: 'after_food')],
        now: _now,
        languageCode: 'bn',
      );
      expect(plan.alarms.first.title, 'amma · ২টি ওষুধ');
      expect(plan.alarms.first.body, contains('খাবারের পরে'));
      expect(plan.alarms[1].title, startsWith('এখনো বাকি: '));
    });

    test(
      'answering one of two changes the reminder instead of removing it',
      () {
        final due = _now.subtract(const Duration(minutes: 2));
        final both = [_dose('a', due), _dose('b', due, name: 'Seclo')];
        final before = planReminders(both, now: _now).onScreen;
        final after = planReminders([
          _dose('a', due, status: 'taken'),
          both.last,
        ], now: _now).onScreen;
        expect(after.keys, before.keys);
        expect(after.values.single.title, 'amma · Seclo');
      },
    );
  });

  group('repeats', () {
    test('two repeats follow, and the last one stays on screen', () {
      final at = _now.add(const Duration(hours: 1));
      final plan = planReminders([_dose('a', at)], now: _now);
      expect(plan.alarms.map((r) => r.at.difference(at).inMinutes), [
        0,
        10,
        20,
      ]);
      expect(plan.alarms.map((r) => r.id).toSet(), hasLength(3));
      expect(plan.alarms[0].replacedAfter, const Duration(minutes: 11));
      expect(plan.alarms[1].replacedAfter, const Duration(minutes: 11));
      expect(plan.alarms[2].replacedAfter, isNull);
    });

    test('opening the app after the first reminder keeps the repeats', () {
      final at = _now.subtract(const Duration(minutes: 5));
      final plan = planReminders([_dose('a', at)], now: _now);
      expect(plan.onScreen, hasLength(1));
      expect(plan.alarms, hasLength(2));
    });

    test('an answered dose has none', () {
      final at = _now.subtract(const Duration(minutes: 5));
      final plan = planReminders([_dose('a', at, status: 'taken')], now: _now);
      expect(plan.alarms, isEmpty);
      expect(plan.onScreen, isEmpty);
    });

    test('can be turned off', () {
      final at = _now.add(const Duration(hours: 1));
      final plan = planReminders(
        [_dose('a', at)],
        now: _now,
        repeatUntilAnswered: false,
      );
      expect(plan.alarms, hasLength(1));
      expect(plan.alarms.single.replacedAfter, isNull);
    });
  });

  group('limits', () {
    test('a large family stays under the phone limit, nearest first', () {
      final doses = _feed(_now, members: 6, perDay: 4);
      final plan = planReminders(doses, now: _now, refreshedAt: _now);
      expect(plan.alarms.length, lessThanOrEqualTo(maxScheduledReminders));
      final first = plan.alarms.where((r) => r.replacedAfter != null);
      expect(first, isNotEmpty);
      // One that is due to be replaced really has a repeat 10 minutes later.
      for (final reminder in first) {
        expect(
          plan.alarms.any(
            (r) =>
                r.at == reminder.at.add(repeatInterval) &&
                r.doseIds.first == reminder.doseIds.first,
          ),
          isTrue,
        );
      }
      // The notice comes before the planned reminders end.
      final notice = plan.alarms.singleWhere((r) => r.id == refreshNoticeId);
      final last = plan.alarms.where((r) => r.doseIds.isNotEmpty).last;
      expect(notice.at.isBefore(last.at), isTrue);
    });
  });

  group('reminders never stop silently', () {
    test('45 days with the app closed and the background top-up running', () {
      // Every reminder that should ring in 45 days, against what was set.
      final end = _now.add(const Duration(days: 45));
      final rang = <DateTime>{};
      var plan = ReminderPlan.empty;
      for (
        var at = _now;
        at.isBefore(end);
        at = at.add(const Duration(hours: 12))
      ) {
        final next = at.add(const Duration(hours: 12));
        plan = planReminders(
          _feed(at, perDay: 3),
          now: at,
          refreshedAt: at,
          repeatUntilAnswered: false,
        );
        for (final alarm in plan.alarms) {
          if (alarm.at.isBefore(next)) {
            expect(alarm.doseIds, isNotEmpty, reason: 'no needless notice');
            rang.add(alarm.at.toUtc());
          }
        }
      }
      expect(rang, hasLength(45 * 3));
    });

    test('if the phone blocks every top-up, the notice comes in time', () {
      final plan = planReminders(_feed(_now), now: _now, refreshedAt: _now);
      final notice = plan.alarms.singleWhere((r) => r.id == refreshNoticeId);
      expect(notice.doseIds, isEmpty);
      expect(notice.at.toLocal().hour, 10);
      final days = notice.at.difference(_now).inHours / 24;
      expect(days, inInclusiveRange(25, 28));
    });

    test('a course that ends normally gets no notice', () {
      final course = _feed(_now, perDay: 2).take(14).toList();
      final plan = planReminders(course, now: _now, refreshedAt: _now);
      expect(plan.alarms.any((r) => r.id == refreshNoticeId), isFalse);
    });

    test('weekly and monthly medicines do get one', () {
      for (final every in [7, 28]) {
        final plan = planReminders(
          _feed(_now, everyDays: every).skip(every == 28 ? 1 : 0).toList(),
          now: _now,
          refreshedAt: _now,
        );
        expect(
          plan.alarms.any((r) => r.id == refreshNoticeId),
          isTrue,
          reason: 'every $every days',
        );
      }
    });

    test('no notice when nothing is planned or nothing was ever loaded', () {
      expect(
        planReminders(const [], now: _now, refreshedAt: _now).alarms,
        isEmpty,
      );
      expect(
        planReminders(
          _feed(_now),
          now: _now,
        ).alarms.any((r) => r.id == refreshNoticeId),
        isFalse,
      );
    });
  });

  test('older saved reminders are still understood', () {
    expect(doseIdsFromPayload('dose:abc'), ['abc']);
    expect(doseIdsFromPayload('doses:a,b|123|1'), ['a', 'b']);
    expect(doseIdsFromPayload('today|123|1'), isEmpty);
    expect(doseIdsFromPayload(null), isEmpty);
  });
}
