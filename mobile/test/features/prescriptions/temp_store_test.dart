import 'dart:io';

import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late PrescriptionTempStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('rx_temp_test_');
    store = PrescriptionTempStore(
      () async => Directory('${root.path}/familymed_rx'),
    );
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'adopt moves the picker copy into our directory under an rx_ name',
    () async {
      final picked = File('${root.path}/picked.jpg')
        ..writeAsBytesSync([1, 2, 3]);

      final adopted = await store.adopt(picked.path, 'abc');

      expect(adopted, '${root.path}/familymed_rx/rx_abc.jpg');
      expect(File(adopted).existsSync(), isTrue);
      expect(
        picked.existsSync(),
        isFalse,
        reason: 'the picker copy is removed',
      );
    },
  );

  test('delete removes our copy and ignores files outside the store', () async {
    final ours = await store.adopt(
      (File('${root.path}/p.jpg')..writeAsBytesSync([1])).path,
      'one',
    );
    final foreign = File('${root.path}/keep.jpg')..writeAsBytesSync([1]);

    await store.delete(ours);
    await store.delete(foreign.path);

    expect(File(ours).existsSync(), isFalse);
    expect(
      foreign.existsSync(),
      isTrue,
      reason: 'never delete files we did not create',
    );
  });

  test('clearStale removes only rx_ files in our directory', () async {
    final dir = Directory('${root.path}/familymed_rx')..createSync();
    final stale = File('${dir.path}/rx_old.jpg')..writeAsBytesSync([1]);
    final other = File('${dir.path}/notes.txt')..writeAsBytesSync([1]);
    final gallery = File('${root.path}/rx_gallery.jpg')..writeAsBytesSync([1]);

    await store.clearStale();

    expect(stale.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
    expect(
      gallery.existsSync(),
      isTrue,
      reason: 'files outside our directory are never touched',
    );
  });
}
