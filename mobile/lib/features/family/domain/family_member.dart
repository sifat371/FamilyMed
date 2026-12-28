class FamilyMember {
  const FamilyMember({
    required this.id,
    required this.name,
    required this.relationship,
    this.dateOfBirth,
    required this.preferredLanguage,
    required this.timezone,
    this.familyId = '',
    this.linkedUserId,
    this.alertUserId,
    this.alertAfterMinutes,
  });

  factory FamilyMember.fromJson(Map<String, dynamic> json) {
    final rawDate = json['date_of_birth'] as String?;
    return FamilyMember(
      id: json['id'] as String,
      name: json['name'] as String,
      relationship: json['relationship'] as String,
      dateOfBirth: rawDate == null ? null : DateTime.parse(rawDate),
      preferredLanguage: json['preferred_language'] as String,
      timezone: json['timezone'] as String,
      familyId: json['family_id'] as String? ?? '',
      linkedUserId: json['linked_user_id'] as String?,
      alertUserId: json['alert_user_id'] as String?,
      alertAfterMinutes: json['alert_after_minutes'] as int?,
    );
  }

  final String id;
  final String name;
  final String relationship;
  final DateTime? dateOfBirth;
  final String preferredLanguage;
  final String timezone;
  final String familyId;

  /// The account that uses this person's own phone.
  final String? linkedUserId;

  /// Who hears about a dose nobody marked, and after how long. Null means off.
  final String? alertUserId;
  final int? alertAfterMinutes;
}
