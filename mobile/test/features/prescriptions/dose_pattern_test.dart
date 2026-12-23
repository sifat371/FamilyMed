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

  test('non-daily or conditional wording never prefills, even with a clean pattern', () {
    for (final instruction in [
      '1+0+1 weekly',
      '1+0+1 every 8 hours',
      '1+0+1 alternate days',
      '1+0+1 SOS',
      '1+0+1 if needed',
      '1+0+1 প্রয়োজনে',
      '1+0+1 সপ্তাহে একবার',
    ]) {
      expect(
        buildRoutinePrefill(rawInstruction: instruction, mealRelation: null),
        isNull,
        reason: instruction,
      );
      expect(isNonDailyInstruction(instruction), isTrue, reason: instruction);
    }
  });

  test('an OCR-damaged pattern or a plain amount never prefills', () {
    expect(buildRoutinePrefill(rawInstruction: '1+1+l 5 days', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: '10 units at night', mealRelation: null), isNull);
    expect(buildRoutinePrefill(rawInstruction: 'weekly 1 cap 8 weeks', mealRelation: null), isNull);
  });

  test('four-slot daily pattern and Bangla digits are read', () {
    final four = buildRoutinePrefill(rawInstruction: '1+1+1+1 PC', mealRelation: null);
    expect(four!.times.map((t) => t.period).toList(), ['morning', 'afternoon', 'evening', 'night']);
    final bangla = buildRoutinePrefill(rawInstruction: '১+০+১ খাবারের পরে', mealRelation: 'after_food');
    expect(bangla!.times.map((t) => t.quantity).toList(), ['1', '1']);
    expect(bangla.rawInstruction, '১+০+১ খাবারের পরে');
  });

  test('"everyday" is daily, "every 8 hours" is not', () {
    expect(isNonDailyInstruction('1+0+1 everyday'), isFalse);
    expect(isNonDailyInstruction('1+0+1 every 8 hours'), isTrue);
  });
}
