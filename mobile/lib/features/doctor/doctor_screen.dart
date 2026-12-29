import 'package:familymed/core/phone/phone_actions.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/doctor/doctor_page.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/presentation/plan_text.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// One page to show or send to a doctor or pharmacist.
class DoctorScreen extends ConsumerWidget {
  const DoctorScreen({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final page = ref.watch(doctorPageProvider(memberId));
    final name = ref.watch(familyMemberProvider(memberId)).valueOrNull?.name;
    final ready = page.valueOrNull;
    final hasMedicine =
        ready != null && (ready.current.isNotEmpty || ready.past.isNotEmpty);

    Future<void> send() async {
      try {
        await ref
            .read(phoneActionsProvider)
            .sendText(doctorText(context, name!, ready!));
      } on Object {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.shareFailed)));
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.doctorPage)),
      body: SafeArea(
        child: page.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ListView(
            children: [
              FamilyMedLoadError(
                onRetry: () => ref.invalidate(doctorPageProvider(memberId)),
              ),
            ],
          ),
          data: (page) => _Page(name: name ?? '', page: page),
        ),
      ),
      bottomNavigationBar: hasMedicine && name != null
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: const Key('sendDoctorPage'),
                onPressed: send,
                child: Text(l10n.doctorSend),
              ),
            )
          : null,
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.name, required this.page});

  final String name;
  final DoctorPage page;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final quiet = text.bodyMedium?.copyWith(
      color: FamilyMedColors.textSecondary,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Text(name, style: text.headlineSmall),
        Text(_today(context), style: quiet),
        const SizedBox(height: 10),
        if (page.current.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(l10n.doctorNothing, key: const Key('doctorNothing')),
          ),
        for (final (index, line) in page.current.indexed) ...[
          if (index > 0) const Divider(height: 1),
          Padding(
            key: Key('doctor-${line.medicine.id}'),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(_medicineName(line.medicine), style: text.titleLarge),
                Text(_howTaken(context, line), style: text.bodyLarge),
                Text(_since(context, line.medicine), style: quiet),
                if (_marked(l10n, line.marks) case final marked?)
                  Text(marked, style: quiet),
              ],
            ),
          ),
        ],
        if (page.past.isNotEmpty) ...[
          SectionHeader(title: l10n.pastMedicines),
          for (final item in page.past)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(_pastLine(context, item)),
            ),
        ],
        const SizedBox(height: 16),
        Text(l10n.doctorNote, style: quiet),
      ],
    );
  }
}

/// The same page as plain text, to send with any app on the phone.
String doctorText(BuildContext context, String name, DoctorPage page) {
  final l10n = AppLocalizations.of(context);
  return [
    '${l10n.doctorTextTitle(name)}, ${_today(context)}',
    if (page.current.isEmpty) l10n.doctorNothing,
    for (final (index, line) in page.current.indexed)
      [
        '${index + 1}. ${_medicineName(line.medicine)}',
        _howTaken(context, line),
        _since(context, line.medicine),
        ?_marked(l10n, line.marks),
      ].join('\n'),
    if (page.past.isNotEmpty)
      [
        '${l10n.pastMedicines}:',
        for (final item in page.past) '- ${_pastLine(context, item)}',
      ].join('\n'),
    l10n.doctorNote,
  ].join('\n\n');
}

/// With the year: a page that was sent is read much later too.
String _today(BuildContext context) => DateFormat.yMMMd(
  Localizations.localeOf(context).toString(),
).format(DateTime.now());

String _medicineName(MemberMedication item) {
  final name = nameWithStrength(item.displayName, item.strength);
  final form = item.dosageForm?.trim() ?? '';
  return form.isEmpty ? name : '$name ($form)';
}

/// A pause and a missing routine are said, never left for the reader to guess.
String _howTaken(BuildContext context, DoctorLine line) {
  final l10n = AppLocalizations.of(context);
  final plan = line.plan;
  return [
    if (line.medicine.status == 'paused') l10n.pausedStatus,
    // Said aloud, so that a weekly medicine stands apart.
    if (plan.times.isNotEmpty && plan.repeat.kind == RepeatKind.daily)
      l10n.repeatDaily,
    if (plan.times.isEmpty) l10n.doctorNoTimes else planSummary(context, plan),
  ].join(' · ');
}

String _since(BuildContext context, MemberMedication item) =>
    AppLocalizations.of(
      context,
    ).doctorSince(shortDate(context, item.startDate));

String? _marked(AppLocalizations l10n, Marks marks) => marks.total == 0
    ? null
    : [
        l10n.doctorMarked(marks.taken, marks.total),
        if (marks.skipped > 0) l10n.doctorSkipped(marks.skipped),
        if (marks.notMarked > 0) l10n.doctorNotMarked(marks.notMarked),
      ].join(', ');

String _pastLine(BuildContext context, MemberMedication item) => [
  _medicineName(item),
  if (item.endDate case final end?)
    AppLocalizations.of(context).untilDate(shortDate(context, end)),
].join(' · ');
