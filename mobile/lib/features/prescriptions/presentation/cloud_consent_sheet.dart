import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Explicit, per-scan consent before a photo leaves the phone for cloud reading.
/// Returns true only when the user taps the agreement button.
/// [phoneInstead] says that a no goes on with the reader on the phone.
Future<bool> confirmCloudExtraction(
  BuildContext context, {
  bool phoneInstead = false,
}) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      final textTheme = Theme.of(sheetContext).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.rxConsentTitle, style: textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(
                l10n.rxConsentBody,
                key: const Key('cloudConsentBody'),
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.rxConsentNothingAdded,
                style: textTheme.bodyMedium?.copyWith(
                  color: FamilyMedColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('cloudConsentAgree'),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: Text(l10n.rxConsentAgree),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('cloudConsentCancel'),
                onPressed: () => Navigator.of(sheetContext).pop(false),
                child: Text(phoneInstead ? l10n.rxReadOnPhone : l10n.cancel),
              ),
            ],
          ),
        ),
      );
    },
  );
  return agreed == true;
}
