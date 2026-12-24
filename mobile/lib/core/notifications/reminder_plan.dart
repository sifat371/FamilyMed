import 'dart:math';

import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';

/// Some Android phones refuse more than 500 alarms per app. Keep headroom for
/// the plugin's own bookkeeping and for other alarms the system may hold.
const int maxScheduledReminders = 400;

/// First reminders come before repeats when the limit is tight.
const int maxFirstReminders = 340;

/// "In 15 min", the same in the app and on the notification.
const Duration notificationSnooze = Duration(minutes: 15);

const Duration repeatInterval = Duration(minutes: 10);
const int repeatCount = 2;
const Duration _repeatHorizon = Duration(days: 7);

/// The server plans this many days ahead of the last refresh.
const Duration reminderWindow = Duration(days: 29);
const Duration _refreshNoticeLead = Duration(days: 2);

const String _payloadPrefix = 'doses:';

/// Opens the Today screen instead of one dose.
const String todayTapTarget = 'today';

final int refreshNoticeId = notificationIdForDose('refresh-notice');

class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.doseIds,
    this.replacedAfter,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// Empty for the "open the app" notice, which has nothing to answer.
  final List<String> doseIds;

  /// The next repeat takes this one's place, so they never pile up.
  final Duration? replacedAfter;

  PlannedReminder staying() => PlannedReminder(
    id: id,
    at: at,
    title: title,
    body: body,
    doseIds: doseIds,
  );

  String get payload =>
      doseIds.isEmpty ? todayTapTarget : '$_payloadPrefix${doseIds.join(',')}';
}

class ReminderPlan {
  const ReminderPlan({required this.alarms, required this.onScreen});

  static const empty = ReminderPlan(alarms: [], onScreen: {});

  /// Alarms still to come, soonest first.
  final List<PlannedReminder> alarms;

  /// What a reminder that already appeared should say now, by id. A reminder
  /// on screen that is missing here has been answered.
  final Map<int, PlannedReminder> onScreen;
}

/// Turns open doses into reminders: one per person and time, repeated until
/// answered, plus a notice before the phone runs out of planned reminders.
ReminderPlan planReminders(
  List<DoseProjection> doses, {
  required DateTime now,
  String languageCode = 'en',
  bool repeatUntilAnswered = true,
  DateTime? refreshedAt,
}) {
  final text = _ReminderText(languageCode);
  final groups = <String, List<DoseProjection>>{};
  for (final dose in doses) {
    if (isFinalDoseStatus(dose.status)) continue;
    final minute =
        dose.effectiveReminderAt.millisecondsSinceEpoch ~/
        Duration.millisecondsPerMinute;
    groups.putIfAbsent('${dose.familyMemberId}|$minute', () => []).add(dose);
  }

  final first = <PlannedReminder>[];
  final repeats = <PlannedReminder>[];
  final onScreen = <int, PlannedReminder>{};
  final nextRepeat = <int, int>{};
  for (final MapEntry(:key, value: group) in groups.entries) {
    group.sort((a, b) => a.id.compareTo(b.id));
    final due = group.first.effectiveReminderAt;
    final repeated =
        repeatUntilAnswered && due.isBefore(now.add(_repeatHorizon));
    for (var attempt = 0; attempt <= (repeated ? repeatCount : 0); attempt++) {
      final reminder = PlannedReminder(
        id: notificationIdForDose('$key#$attempt'),
        at: due.add(repeatInterval * attempt),
        title: text.title(group, again: attempt > 0),
        body: text.body(group),
        doseIds: [for (final dose in group) dose.id],
        replacedAfter: repeated && attempt < repeatCount
            ? repeatInterval + const Duration(minutes: 1)
            : null,
      );
      if (attempt < repeatCount && repeated) {
        nextRepeat[reminder.id] = notificationIdForDose('$key#${attempt + 1}');
      }
      if (reminder.at.isBefore(now)) {
        onScreen[reminder.id] = reminder;
      } else {
        (attempt == 0 ? first : repeats).add(reminder);
      }
    }
  }

  int soonest(PlannedReminder a, PlannedReminder b) => a.at.compareTo(b.at);
  first.sort(soonest);
  repeats.sort(soonest);
  final kept = first.take(maxFirstReminders).toList();
  final keptRepeats = repeats
      .take(maxScheduledReminders - 1 - kept.length)
      .toList();
  final keptRepeatIds = {for (final repeat in keptRepeats) repeat.id};
  // A reminder may only make way for a repeat that is really coming.
  final alarms = <PlannedReminder>[
    for (final reminder in [...kept, ...keptRepeats])
      reminder.replacedAfter == null ||
              keptRepeatIds.contains(nextRepeat[reminder.id])
          ? reminder
          : reminder.staying(),
  ];

  final notice = _refreshNotice(
    doses,
    lastPlanned: kept.length < first.length ? kept.last.at : null,
    now: now,
    refreshedAt: refreshedAt,
    text: text,
  );
  if (notice != null) alarms.add(notice);
  alarms.sort(soonest);
  return ReminderPlan(alarms: alarms, onScreen: onScreen);
}

/// Reminders are planned about a month ahead and topped up in the background.
/// If the phone blocks that for weeks, say so before they stop.
PlannedReminder? _refreshNotice(
  List<DoseProjection> doses, {
  required DateTime? lastPlanned,
  required DateTime now,
  required DateTime? refreshedAt,
  required _ReminderText text,
}) {
  DateTime end;
  if (lastPlanned != null) {
    end = lastPlanned;
  } else {
    if (refreshedAt == null) return null;
    end = refreshedAt.add(reminderWindow);
    if (!_anyRoutineContinues(doses, end)) return null;
  }
  // Mid-morning on this phone, not in the middle of the night.
  final day = end.subtract(_refreshNoticeLead).toLocal();
  var at = DateTime(day.year, day.month, day.day, 10);
  final earliest = now.add(const Duration(hours: 1));
  if (at.isBefore(earliest)) at = earliest.toLocal();
  return PlannedReminder(
    id: refreshNoticeId,
    at: at,
    title: text.refreshTitle,
    body: text.refreshBody,
    doseIds: const [],
  );
}

/// A finished course leaves a gap at the end of the window that is longer than
/// its own rhythm. A routine with a single dose in the window is rare enough
/// (every 15 to 30 days) that it must be assumed to continue.
bool _anyRoutineContinues(List<DoseProjection> doses, DateTime end) {
  final bySchedule = <String, List<DateTime>>{};
  for (final dose in doses) {
    bySchedule.putIfAbsent(dose.scheduleId, () => []).add(dose.scheduledAt);
  }
  for (final times in bySchedule.values) {
    if (times.length == 1) return true;
    times.sort();
    var gap = Duration.zero;
    for (var i = 1; i < times.length; i++) {
      final step = times[i].difference(times[i - 1]);
      if (step > gap) gap = step;
    }
    if (!times.last.add(gap).isBefore(end)) return true;
  }
  return false;
}

bool isFinalDoseStatus(String status) =>
    status == 'taken' || status == 'skipped' || status == 'missed';

/// Dose ids inside a notification payload, or an empty list.
List<String> doseIdsFromPayload(String? payload) {
  if (payload == null) return const [];
  payload = payload.split('|').first;
  for (final prefix in const [_payloadPrefix, 'dose:']) {
    if (payload.startsWith(prefix)) {
      return payload
          .substring(prefix.length)
          .split(',')
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
    }
  }
  return const [];
}

int notificationIdForDose(String key) {
  var hash = 0x811c9dc5;
  for (final codeUnit in key.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return max(hash, 1);
}

String notificationTitleForDose(DoseProjection dose) =>
    _withMember(dose, _medicine(dose));

String _medicine(DoseProjection dose) =>
    dose.strength == null || dose.strength!.trim().isEmpty
    ? dose.medicationName
    : '${dose.medicationName} ${dose.strength}';

String _withMember(DoseProjection dose, String what) {
  final member = dose.familyMemberName?.trim();
  return member == null || member.isEmpty ? what : '$member · $what';
}

/// Notification words. They are needed where no screen, and so no
/// AppLocalizations, exists: in the background.
class _ReminderText {
  _ReminderText(String languageCode) : _bn = languageCode == 'bn';

  final bool _bn;

  String title(List<DoseProjection> group, {required bool again}) {
    final what = group.length == 1
        ? _medicine(group.first)
        : _bn
        ? '${_bnDigits(group.length)}টি ওষুধ'
        : '${group.length} medicines';
    final title = _withMember(group.first, what);
    if (!again) return title;
    return _bn ? 'এখনো বাকি: $title' : 'Still waiting: $title';
  }

  String body(List<DoseProjection> group) {
    if (group.length == 1) return _amount(group.first);
    return group
        .map((dose) => '• ${_medicine(dose)}: ${_amount(dose)}')
        .join('\n');
  }

  String _amount(DoseProjection dose) {
    final amount = doseAmount(
      dose.quantityText,
      dose.unit,
      _bn ? 'bn' : 'en',
    );
    final meal = switch (dose.mealRelation) {
      'before_food' => _bn ? 'খাবারের আগে' : 'before food',
      'after_food' => _bn ? 'খাবারের পরে' : 'after food',
      'with_food' => _bn ? 'খাবারের সঙ্গে' : 'with food',
      _ => null,
    };
    return meal == null ? amount : '$amount, $meal';
  }

  String get refreshTitle =>
      _bn ? 'রিমাইন্ডার চালু রাখুন' : 'Keep your reminders going';

  String get refreshBody => _bn
      ? 'ওষুধের রিমাইন্ডার শিগগিরই শেষ হয়ে যাবে। চালু রাখতে ইন্টারনেট চালু করে অ্যাপটি খুলুন।'
      : 'Medicine reminders will run out soon. Open the app with internet on to continue them.';

  static String _bnDigits(int value) => value
      .toString()
      .split('')
      .map((digit) => String.fromCharCode(0x09E6 + int.parse(digit)))
      .join();
}
