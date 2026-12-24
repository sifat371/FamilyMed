import 'package:familymed/features/history/domain/member_history.dart';
import 'package:intl/intl.dart';

class WeekDay {
  const WeekDay(this.date, {required this.taken, required this.total});

  final DateTime date;
  final int taken;

  /// Doses whose time has come. A dose later today is not a gap.
  final int total;

  double? get share => total == 0 ? null : taken / total;
}

/// The last seven days, today last, on the calendar where the person lives.
List<WeekDay> lastWeek(MemberHistory history, {required DateTime now}) {
  final today = DateTime.parse(history.toDate);
  final byDate = {for (final day in history.days) day.localDate: day.doses};
  return [
    for (var back = 6; back >= 0; back--)
      () {
        final date = DateTime(today.year, today.month, today.day - back);
        final statuses = [
          for (final item
              in byDate[DateFormat('yyyy-MM-dd', 'en').format(date)] ??
                  const <HistoryDose>[])
            item.dose.statusAt(now),
        ].where((status) => status != 'upcoming');
        return WeekDay(
          date,
          taken: statuses.where((status) => status == 'taken').length,
          total: statuses.length,
        );
      }(),
  ];
}
