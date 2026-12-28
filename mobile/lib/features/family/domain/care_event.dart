import 'package:familymed/core/formatters/bangla_grammar.dart';
import 'package:familymed/core/formatters/quantity_format.dart';

/// Something this person should hear about somebody else.
class CareEvent {
  const CareEvent({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.familyName,
    this.memberName,
    this.actorName,
    this.doses = const [],
  });

  factory CareEvent.fromJson(Map<String, dynamic> json) => CareEvent(
    id: json['id'] as String,
    kind: json['kind'] as String,
    createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
    familyName: json['family_name'] as String,
    memberName: json['family_member_name'] as String?,
    actorName: json['actor_name'] as String?,
    doses: [
      for (final item in json['doses'] as List)
        (
          medicine: (item as Map)['medication_name'].toString(),
          status: item['status'].toString(),
        ),
    ],
  );

  final String id;
  final String kind;
  final DateTime createdAt;
  final String familyName;
  final String? memberName;
  final String? actorName;
  final List<({String medicine, String status})> doses;

  /// What to say, or null when there is nothing left to tell.
  ///
  /// It says "not marked", never "not taken": nobody knows that.
  ({String title, String body})? notice(String languageCode) {
    final bn = languageCode == 'bn';
    final person = memberName ?? '';
    final actor = actorName ?? (bn ? 'একজন' : 'Someone');
    switch (kind) {
      case 'dose_not_marked':
        final open = doses
            .where((dose) => !const {'taken', 'skipped'}.contains(dose.status))
            .toList();
        if (open.isEmpty) return null;
        final names = open.map((dose) => dose.medicine).toSet().join(', ');
        final count = bn ? banglaDigits('${open.length}') : '${open.length}';
        return bn
            ? (
                title: '$person ওষুধ খেয়েছেন কি না জানাননি',
                body:
                    '$countটি ওষুধ: $names। হয়তো খেয়েছেন, শুধু জানাতে ভুলেছেন। '
                    'একবার খোঁজ নিন।',
              )
            : (
                title: '$person has not marked a medicine',
                body:
                    '$names. It may have been taken without a tap. '
                    'Please ask.',
              );
      case 'person_joined':
        return bn
            ? (title: '$actor যুক্ত হয়েছেন', body: 'এখন আপনাদের ফোন সংযুক্ত।')
            : (title: '$actor joined', body: 'Your phones are now connected.');
      case 'person_left':
        return bn
            ? (
                title: '$actor বেরিয়ে গেছেন',
                body: '${banglaPossessive(actor)} ফোন আর যুক্ত নেই।',
              )
            : (
                title: '$actor left',
                body: 'Their phone is no longer connected.',
              );
      case 'removed':
        return bn
            ? (
                title: 'পরিবারের সঙ্গে সংযোগ শেষ',
                body: 'এই ফোনে তাঁদের ওষুধের তথ্য আর দেখা যাবে না।',
              )
            : (
                title: 'You no longer share this family',
                body: 'Their medicines are not shown on this phone any more.',
              );
    }
    return null;
  }
}
