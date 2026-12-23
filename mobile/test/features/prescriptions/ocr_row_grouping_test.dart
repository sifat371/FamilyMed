import 'package:familymed/features/prescriptions/ocr/ocr_row_grouping.dart';
import 'package:flutter_test/flutter_test.dart';

OcrFragment frag(String text, double left, double top, {double height = 20}) {
  return OcrFragment(
    text: text,
    left: left,
    top: top,
    right: left + 80,
    bottom: top + height,
  );
}

void main() {
  test('keeps medicine name and dose pattern on the same visual row', () {
    final rows = groupOcrRows([
      frag('1+0+1', 300, 102),
      frag('Tab. Metformin 500', 20, 100),
    ]);

    expect(rows, ['Tab. Metformin 500 1+0+1']);
  });

  test('orders rows top to bottom and keeps separate rows apart', () {
    final rows = groupOcrRows([
      frag('Tab. Amlodipine 5', 20, 160),
      frag('1+0+0', 300, 162),
      frag('Rx', 20, 40),
      frag('Tab. Metformin 500', 20, 100),
      frag('1+0+1', 300, 101),
    ]);

    expect(rows, [
      'Rx',
      'Tab. Metformin 500 1+0+1',
      'Tab. Amlodipine 5 1+0+0',
    ]);
  });

  test('a fragment that only grazes a neighbouring row starts a new row', () {
    final rows = groupOcrRows([
      frag('Line one', 10, 100, height: 20),
      frag('Line two', 10, 118, height: 20),
    ]);

    expect(rows, ['Line one', 'Line two']);
  });

  test('blank fragments are dropped and empty input yields no rows', () {
    expect(groupOcrRows([frag('   ', 0, 0)]), isEmpty);
    expect(groupOcrRows(const <OcrFragment>[]), isEmpty);
    expect(groupOcrText(const <OcrFragment>[]), '');
  });

  test('groupOcrText joins rows with newlines in reading order', () {
    final text = groupOcrText([
      frag('B', 10, 60),
      frag('A', 10, 10),
    ]);

    expect(text, 'A\nB');
  });
}
