import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

enum PickFailure { cameraPermission, cameraUnavailable, galleryUnavailable }

class PrescriptionPickException implements Exception {
  const PrescriptionPickException(this.failure);

  final PickFailure failure;
}

/// Camera and gallery access for prescription photos. Null means the user cancelled.
abstract interface class PrescriptionImagePicker {
  Future<String?> capture();

  Future<String?> pickFromGallery();

  /// Returns the photo Android kept when the app was killed mid-picker, if any.
  Future<String?> retrieveLostPath();
}

/// Constrains size and quality so uploads stay far below the 8 MB limit.
const prescriptionMaxWidth = 2000.0;
const prescriptionMaxHeight = 2800.0;
const prescriptionImageQuality = 85;

class ImagePickerPrescriptionPicker implements PrescriptionImagePicker {
  ImagePickerPrescriptionPicker([ImagePicker? picker])
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> capture() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: prescriptionMaxWidth,
        maxHeight: prescriptionMaxHeight,
        imageQuality: prescriptionImageQuality,
      );
      return file?.path;
    } on PlatformException catch (error) {
      final denied = (error.code).toLowerCase().contains('denied');
      throw PrescriptionPickException(
        denied ? PickFailure.cameraPermission : PickFailure.cameraUnavailable,
      );
    }
  }

  @override
  Future<String?> pickFromGallery() async {
    try {
      // Android's photo picker needs no storage permission.
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: prescriptionMaxWidth,
        maxHeight: prescriptionMaxHeight,
        imageQuality: prescriptionImageQuality,
      );
      return file?.path;
    } on PlatformException {
      throw const PrescriptionPickException(PickFailure.galleryUnavailable);
    }
  }

  @override
  Future<String?> retrieveLostPath() async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty) return null;
      return response.file?.path;
    } on Object {
      return null;
    }
  }
}

final prescriptionImagePickerProvider = Provider<PrescriptionImagePicker>((ref) {
  return ImagePickerPrescriptionPicker();
});
