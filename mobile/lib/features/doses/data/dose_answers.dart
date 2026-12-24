import 'package:familymed/core/notifications/reminder_plan.dart'
    show notificationSnooze;
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const snoozedAnswer = 'snoozed';

/// Answers shown at once on every screen, while they are saved and sent.
///
/// The state maps a dose to its new status and holds only answers that today's
/// saved picture does not show yet.
class DoseAnswers extends StateNotifier<Map<String, String>> {
  DoseAnswers(this._ref, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const {});

  final Ref _ref;
  final DateTime Function() _now;
  final Map<String, int> _latest = {};
  int _counter = 0;

  /// [atScheduledTime] is for a dose somebody took on time but nobody recorded.
  Future<bool> taken(
    List<DoseProjection> doses, {
    bool atScheduledTime = false,
  }) => _answer(doses, 'taken', (repository) async {
    final now = _now().toUtc();
    if (!atScheduledTime) {
      await repository.markAllTaken(_ids(doses), occurredAt: now);
      return;
    }
    for (final dose in doses) {
      await repository.markTaken(dose.id, occurredAt: dose.scheduledAt);
    }
  });

  Future<bool> notTaken(DoseProjection dose) => _answer(
    [dose],
    'skipped',
    (repository) => repository.skip(dose.id, occurredAt: _now().toUtc()),
  );

  Future<bool> snooze(List<DoseProjection> doses) =>
      _answer(doses, snoozedAnswer, (repository) {
        final now = _now().toUtc();
        return repository.snoozeAll(
          _ids(doses),
          occurredAt: now,
          snoozedUntil: now.add(notificationSnooze),
        );
      });

  /// Changes an answer that was already given.
  Future<bool> change(DoseProjection dose, {required bool taken}) =>
      _answer([dose], taken ? 'taken' : 'skipped', (repository) {
        final now = _now().toUtc();
        final scheduled = dose.scheduledAt.toUtc();
        return repository.correct(
          dose.id,
          occurredAt: now,
          newStatus: taken ? 'taken' : 'skipped',
          effectiveAt: scheduled.isAfter(now) ? now : scheduled,
        );
      });

  Future<bool> undo(List<DoseProjection> doses) => _answer(
    doses,
    'pending',
    (repository) => repository.reopen(_ids(doses), occurredAt: _now().toUtc()),
  );

  static List<String> _ids(List<DoseProjection> doses) => [
    for (final dose in doses) dose.id,
  ];

  Future<bool> _answer(
    List<DoseProjection> doses,
    String status,
    Future<void> Function(DoseRepository repository) save,
  ) async {
    final turn = ++_counter;
    for (final dose in doses) {
      _latest[dose.id] = turn;
    }
    state = {...state, for (final dose in doses) dose.id: status};
    var saved = true;
    try {
      await save(_ref.read(doseRepositoryProvider));
    } on Object {
      saved = false;
    }
    if (!mounted) return saved;
    _ref.invalidate(todayProvider);
    try {
      await _ref.read(todayProvider.future);
    } on Object {
      // The screen shows its own retry.
    }
    if (mounted) {
      // A newer answer for the same dose is still on its way: leave it shown.
      final done = _latest.entries
          .where((entry) => entry.value == turn)
          .map((entry) => entry.key)
          .toSet();
      _latest.removeWhere((id, _) => done.contains(id));
      state = {
        for (final entry in state.entries)
          if (!done.contains(entry.key)) entry.key: entry.value,
      };
    }
    return saved;
  }
}

final doseAnswersProvider =
    StateNotifierProvider<DoseAnswers, Map<String, String>>(DoseAnswers.new);
