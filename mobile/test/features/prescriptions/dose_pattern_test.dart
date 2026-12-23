import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('1+0+1 prefills morning and night only, with editable default times', () {
    final prefill = buildRoutinePrefill(
      rawInstruction: '1+0+1 PC',
      mealRelation: 'after_food',
    );

    expect(prefill, isNotNull);
    expect(prefill!.rawInstruction, '1+0+1 PC');
    expect(prefill.mealRelation, 'after_food');
    expect(prefill.times.map((t) => (t.period, t.localTime, t.quantity)).toList(), [
      ('morning', '08:00', '1'),
      ('night', '20:00', '1'),
    ]);
  });

  test('spaced pattern and decimal quantities are read', () {
    final prefill = buildRoutinePrefill(
      rawInstruction: '1 + 0.5 + 1',
      mealRelation: 'any',
    );

    expect(prefill!.times.map((t) => t.quantity).toList(), ['1', '0.5', '1']);
    expect(prefill.times.map((t) => t.period).toList(), [
      'morning',
      'afternoon',
      'night',
    ]);
    // "any" from the prescription contract becomes "none" on the schedule API.
    expect(prefill.mealRelation, 'none');
  });

  test('missing, malformed, all-zero or ambiguous patterns prefill nothing', () {
    expect(buildRoutinePrefill(rawInstruction: null, mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '  ', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: 'after food', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '1+0', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '0+0+0', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '1+0+1 or 2+0+2', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '50+0+1', mealRelation: null), isNull);
  });

  test('unknown meal relation falls back to unspecified', () {
    final prefill = buildRoutinePrefill(
      rawInstruction: '1+1+1',
      mealRelation: 'weird',
    );
    expect(prefill!.mealRelation, 'unspecified');
    expect(prefill.times, hasLength(3));
  });
}
