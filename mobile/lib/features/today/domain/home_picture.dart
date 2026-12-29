import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';

/// After this long, "take it now" is no longer safe advice: the dose may have
/// been taken without an answer, or the next one may be close. The app then
/// asks what happened instead.
const Duration lateAfter = Duration(hours: 1);

/// The shortest time after which the family can be told. From then on, Home must
/// not say that nothing is left to do.
const Duration openElsewhereAfter = Duration(minutes: 15);

enum DoseMoment { taken, missed, due, late, later }

/// One person's day, sorted by what each dose needs from the reader.
class PersonDay {
  PersonDay(
    this.group, {
    required DateTime now,
    Map<String, String> answers = const {},
  }) {
    final open = <DoseProjection>[];
    for (final dose in group.doses) {
      switch (answers[dose.id] ?? dose.statusAt(now)) {
        case 'taken':
          _moments[dose.id] = DoseMoment.taken;
        case 'skipped' || 'missed':
          _moments[dose.id] = DoseMoment.missed;
        case 'pending'
            when !dose.scheduledAt.isAfter(now) &&
                !(dose.snoozedUntil?.isAfter(now) ?? false):
          open.add(dose);
        default:
          _moments[dose.id] = DoseMoment.later;
      }
    }
    // Newest first, so an older open dose of the same medicine is never
    // offered as "now" beside it. One tap must not record it twice.
    open.sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
    final dueMedicines = <String>{};
    for (final dose in open) {
      final waiting = now.difference(dose.effectiveReminderAt);
      final isDue =
          waiting <= lateAfter && dueMedicines.add(dose.memberMedicationId);
      _moments[dose.id] = isDue ? DoseMoment.due : DoseMoment.late;
      if (waiting >= openElsewhereAfter) _waitsLong = true;
    }
  }

  final TodayMemberGroup group;
  final Map<String, DoseMoment> _moments = {};
  bool _waitsLong = false;

  late final List<DoseProjection> doses = [...group.doses]
    ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

  DoseMoment momentOf(DoseProjection dose) => _moments[dose.id]!;

  List<DoseProjection> _only(DoseMoment moment) =>
      doses.where((dose) => momentOf(dose) == moment).toList();

  late final List<DoseProjection> taken = _only(DoseMoment.taken);
  late final List<DoseProjection> missed = _only(DoseMoment.missed);
  late final List<DoseProjection> due = _only(DoseMoment.due);
  late final List<DoseProjection> late_ = _only(DoseMoment.late);
  late final List<DoseProjection> later = _only(DoseMoment.later)
    ..sort((a, b) => a.effectiveReminderAt.compareTo(b.effectiveReminderAt));

  /// Whether this phone should ask for the answer when it is time. A person who
  /// uses their own phone is asked there.
  bool get isAskedHere => group.canChange && !group.hasOwnPhone;

  /// Open for a while, and not this phone's to ask about.
  bool get isUnmarkedElsewhere =>
      !isAskedHere && _waitsLong && (due.isNotEmpty || late_.isNotEmpty);

  /// The reader is this person, so the app says "you".
  bool get isSelf =>
      group.myRole == 'self' || isSelfRelationship(group.relationship);
}

bool isSelfRelationship(String relationship) =>
    const {'self', 'myself'}.contains(relationship.trim().toLowerCase());

enum HomeMoment { due, late, calm }

/// The one thing the home screen puts in front of the reader.
class HomePicture {
  HomePicture._(this.people, this.moment, this.person, this.lateDose);

  factory HomePicture.of(List<PersonDay> people, {String? focusDoseId}) {
    // A tapped reminder brings its own person to the front.
    final ordered = [...people];
    if (focusDoseId != null) {
      final index = ordered.indexWhere(
        (person) => person.doses.any((dose) => dose.id == focusDoseId),
      );
      if (index > 0) ordered.insert(0, ordered.removeAt(index));
    }
    for (final person in ordered) {
      final tapped = person.doses.any((dose) => dose.id == focusDoseId);
      if (person.due.isNotEmpty &&
          (person.isAskedHere || (tapped && person.group.canChange))) {
        return HomePicture._(people, HomeMoment.due, person, null);
      }
    }
    for (final person in ordered) {
      if (person.late_.isNotEmpty && person.group.canChange) {
        return HomePicture._(
          people,
          HomeMoment.late,
          person,
          person.late_.first,
        );
      }
    }
    return HomePicture._(people, HomeMoment.calm, null, null);
  }

  final List<PersonDay> people;
  final HomeMoment moment;
  final PersonDay? person;
  final DoseProjection? lateDose;

  /// Not everything went as planned, or something is still open elsewhere.
  bool get anyMissed => people.any(
    (person) =>
        person.missed.isNotEmpty ||
        person.due.isNotEmpty ||
        person.late_.isNotEmpty,
  );
}

/// Doses of one person at one time, for the "coming up" list.
class UpcomingDoses {
  const UpcomingDoses(this.doses);

  final List<DoseProjection> doses;

  DoseProjection get first => doses.first;
}

/// What comes next, from today's plan and the reminders saved on this phone.
List<UpcomingDoses> upcomingDoses(
  Iterable<DoseProjection> doses, {
  required DateTime now,
  int limit = 3,
}) {
  final byId = <String, DoseProjection>{};
  for (final dose in doses) {
    final open = dose.status == 'upcoming' || dose.status == 'pending';
    if (open && dose.effectiveReminderAt.isAfter(now)) {
      byId.putIfAbsent(dose.id, () => dose);
    }
  }
  final groups = <String, List<DoseProjection>>{};
  for (final dose in byId.values) {
    final at = dose.effectiveReminderAt.millisecondsSinceEpoch ~/ 60000;
    groups.putIfAbsent('$at|${dose.familyMemberId}', () => []).add(dose);
  }
  final result = groups.values.map(UpcomingDoses.new).toList()
    ..sort(
      (a, b) =>
          a.first.effectiveReminderAt.compareTo(b.first.effectiveReminderAt),
    );
  return result.take(limit).toList();
}
