import 'package:familymed/features/prescriptions/ocr/ocr_row_grouping.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class PrescriptionOcrResult {
  const PrescriptionOcrResult({required this.text, required this.rowCount});

  /// Rows joined by newlines, in reading order. Empty when no text was found.
  final String text;
  final int rowCount;

  bool get foundText => rowCount > 0;
}

/// Reads printed text from a prescription photo on the device.
abstract interface class PrescriptionTextReader {
  Future<PrescriptionOcrResult> readImage(String imagePath);
}

/// Google ML Kit (Latin). The recognizer is always closed after one read.
class MlKitPrescriptionTextReader implements PrescriptionTextReader {
  const MlKitPrescriptionTextReader();

  @override
  Future<PrescriptionOcrResult> readImage(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final input = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(input);
      final fragments = <OcrFragment>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final box = line.boundingBox;
          fragments.add(
            OcrFragment(
              text: line.text,
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
            ),
          );
        }
      }
      final rows = groupOcrRows(fragments);
      return PrescriptionOcrResult(text: rows.join('\n'), rowCount: rows.length);
    } finally {
      await recognizer.close();
    }
  }
}

final prescriptionTextReaderProvider = Provider<PrescriptionTextReader>((ref) {
  return const MlKitPrescriptionTextReader();
});
