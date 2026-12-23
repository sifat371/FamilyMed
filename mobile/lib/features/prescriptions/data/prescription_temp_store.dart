import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Owns the temporary prescription photo copies.
///
/// Every copy lives in `<temp>/familymed_rx/` and is named `rx_<creation id>.jpg`.
/// Cleanup only ever touches files that match this layout, so it never deletes
/// photos from the picker or anything else.
class PrescriptionTempStore {
  PrescriptionTempStore(this._root);

  static const directoryName = 'familymed_rx';
  static const filePrefix = 'rx_';

  final Future<Directory> Function() _root;

  Future<Directory> _directory() async {
    final dir = await _root();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Copies a picked photo into the store and removes the picker's own copy.
  Future<String> adopt(String sourcePath, String creationId) async {
    final dir = await _directory();
    final destination = p.join(dir.path, '$filePrefix$creationId.jpg');
    File(sourcePath).copySync(destination);
    _deleteQuietly(sourcePath);
    return destination;
  }

  /// Deletes one of our copies. Paths outside the store are ignored.
  Future<void> delete(String path) async {
    final dir = await _directory();
    final name = p.basename(path);
    if (p.dirname(path) != dir.path || !name.startsWith(filePrefix)) return;
    _deleteQuietly(path);
  }

  /// Removes leftovers from earlier sessions. Best effort; never throws.
  Future<void> clearStale() async {
    try {
      final dir = await _directory();
      for (final entity in dir.listSync()) {
        if (entity is File && p.basename(entity.path).startsWith(filePrefix)) {
          _deleteQuietly(entity.path);
        }
      }
    } on Object {
      // Nothing to clean, or no temp directory on this platform.
    }
  }

  void _deleteQuietly(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // Best effort: the OS also clears the temp directory.
    }
  }
}

final prescriptionTempStoreProvider = Provider<PrescriptionTempStore>((ref) {
  return PrescriptionTempStore(() async {
    final base = await getTemporaryDirectory();
    return Directory(p.join(base.path, PrescriptionTempStore.directoryName));
  });
});
