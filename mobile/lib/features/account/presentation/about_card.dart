import 'package:familymed/core/app_info.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// About block for the Me screen: not-medical-advice notice, version, support,
/// medicine data attribution and open-source licences.
class AboutCard extends StatelessWidget {
  const AboutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('aboutCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.ctNotMedicalAdvice,
                    key: const Key('notMedicalAdvice'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.ctVersionLabel),
              subtitle: Text('$appVersionName ($appBuildNumber)'),
              key: const Key('appVersionTile'),
            ),
            if (supportEmail.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                key: const Key('supportTile'),
                leading: const Icon(Icons.mail_outline),
                title: Text(l10n.ctSupportLabel),
                subtitle: Text(supportEmail),
                onTap: () => launchUrl(
                  Uri(scheme: 'mailto', path: supportEmail),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              l10n.ctMedicineDataNote,
              key: const Key('medicineDataNote'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('openLicencesButton'),
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: l10n.appName,
                  applicationVersion: appVersionName,
                ),
                child: Text(l10n.ctOpenLicences),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
