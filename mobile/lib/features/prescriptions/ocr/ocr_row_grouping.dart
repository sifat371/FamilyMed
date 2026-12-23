/// Groups OCR text fragments into visual rows.
///
/// A printed prescription puts the medicine name, strength and dose pattern on
/// one visual row. ML Kit may return them as separate blocks, so we merge
/// fragments whose vertical extents overlap, then read each row left to right.
library;

class OcrFragment {
  const OcrFragment({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get height => bottom - top;
  double get centerY => (top + bottom) / 2;
}

/// Minimum shared height, as a fraction of the shorter fragment, to be one row.
const _minimumOverlapRatio = 0.5;

/// Returns text rows in reading order. Each row is its fragments joined left to right.
List<String> groupOcrRows(Iterable<OcrFragment> fragments) {
  final items = fragments
      .where((fragment) => fragment.text.trim().isNotEmpty)
      .toList()
    ..sort((a, b) => a.centerY.compareTo(b.centerY));

  final rows = <_Row>[];
  for (final fragment in items) {
    _Row? match;
    for (final row in rows) {
      if (row.accepts(fragment)) {
        match = row;
        break;
      }
    }
    if (match == null) {
      rows.add(_Row(fragment));
    } else {
      match.add(fragment);
    }
  }

  rows.sort((a, b) => a.top.compareTo(b.top));
  return rows
      .map((row) => row.text)
      .where((text) => text.isNotEmpty)
      .toList(growable: false);
}

/// Returns the grouped rows as one string, one row per line.
String groupOcrText(Iterable<OcrFragment> fragments) {
  return groupOcrRows(fragments).join('\n');
}

class _Row {
  _Row(OcrFragment first) {
    _members.add(first);
    _top = first.top;
    _bottom = first.bottom;
  }

  final List<OcrFragment> _members = <OcrFragment>[];
  late double _top;
  late double _bottom;

  double get top => _top;

  bool accepts(OcrFragment fragment) {
    final overlap = _min(_bottom, fragment.bottom) - _max(_top, fragment.top);
    if (overlap <= 0) return false;
    final shorter = _min(_bottom - _top, fragment.height);
    if (shorter <= 0) return false;
    return overlap / shorter >= _minimumOverlapRatio;
  }

  void add(OcrFragment fragment) {
    _members.add(fragment);
    _top = _min(_top, fragment.top);
    _bottom = _max(_bottom, fragment.bottom);
  }

  String get text {
    final sorted = [..._members]..sort((a, b) => a.left.compareTo(b.left));
    return sorted.map((fragment) => fragment.text.trim()).join(' ');
  }
}

double _min(double a, double b) => a < b ? a : b;
double _max(double a, double b) => a > b ? a : b;
