import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

List<String>? _quantities(String instruction) => buildRoutinePrefill(
  rawInstruction: instruction,
  mealRelation: null,
)?.times.map((time) => '${time.period} ${time.quantity}').toList();

void main() {
  test('a dose the reader was not sure of is never filled in', () {
    for (final written in ['1+0+1 (?)', '২+০+০ ৪ দিন (?)']) {
      expect(
        buildRoutinePrefill(rawInstruction: written, mealRelation: null),
        isNull,
      );
    }
  });

  const safe = <String, List<String>>{
    '1/2+0+0': ['morning 0.5'],
    '½+0+½': ['morning 0.5', 'night 0.5'],
    '1+0+1/2': ['morning 1', 'night 0.5'],
    '0+0+1 1 month': ['night 1'],
    '1+0+1 for 2 weeks after food': ['morning 1', 'night 1'],
    '১+০+১ খাবার পর ২ মাস': ['morning 1', 'night 1'],
    '1+0+0 খালি পেটে চলবে': ['morning 1'],
    '1+0+1 30 min before food 2 months': ['morning 1', 'night 1'],
    '1+0+1 খাওয়ার আগে': ['morning 1', 'night 1'],
    '1+0+0 every day': ['morning 1'],
    '(1+1+1)': ['morning 1', 'afternoon 1', 'night 1'],
  };
  safe.forEach((text, expected) {
    test('prefills "$text"', () => expect(_quantities(text), expected));
  });

  // Each of these could be misread as a complete daily dose.
  for (final text in [
    '1+0+1+l',
    '1+1+l',
    '1+0+1/3+',
    '1/2/2+0+0',
    '3/4+0+1/',
    '11+0+1',
    '14+0+10 units',
    '10+0+10',
    '1+0+1 weekly',
    '1+0+1 3 days a week',
    '1+0+1 alternate day',
    '1+0+1 if fever',
    '1+0+1 প্রয়োজনে',
    '1+0+1 ব্যথা হলে',
    '1+0+0 once a month',
    '1+0+1 bd',
    '1+0+0 every 2 days',
    '2+0+0 5 days then 1+0+0 5 days',
    '1+0+1 5 days then stop 2 days',
    '1+0+1 half tab at night',
    '1 tab weekly',
    'সপ্তাহে ১টি',
  ]) {
    test('prefills nothing for "$text"', () => expect(_quantities(text), isNull));
  }

  test('a length is not a frequency', () {
    expect(isNonDailyInstruction('0+0+1 1 month'), isFalse);
    expect(isNonDailyInstruction('১+০+১ ২ সপ্তাহ'), isFalse);
    expect(isNonDailyInstruction('1 tab weekly 8 weeks'), isTrue);
    expect(isNonDailyInstruction('সপ্তাহে ১টি'), isTrue);
    expect(isNonDailyInstruction('প্রয়োজনে'), isTrue);
  });
}
