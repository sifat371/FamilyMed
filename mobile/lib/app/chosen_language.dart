import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Picked on the welcome screen. Until then the phone's language is used, and
/// after signing in the account's.
final chosenLanguageProvider = StateProvider<String?>((ref) => null);
