/// The accounts that share one family, as the server describes them.
class FamilyCircle {
  const FamilyCircle({
    required this.id,
    required this.name,
    required this.myRole,
    required this.people,
    this.invitations = const [],
  });

  factory FamilyCircle.fromJson(Map<String, dynamic> json) => FamilyCircle(
    id: json['id'] as String,
    name: json['name'] as String,
    myRole: json['my_role'] as String,
    people: [
      for (final item in json['people'] as List)
        CirclePerson.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
    invitations: [
      for (final item in json['invitations'] as List)
        Invitation.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
  );

  final String id;
  final String name;

  /// owner | caregiver | viewer | self
  final String myRole;
  final List<CirclePerson> people;
  final List<Invitation> invitations;

  bool get isMine => myRole == 'owner';
  bool get canChange => myRole == 'owner' || myRole == 'caregiver';
  bool get isShared => people.length > 1;
}

class CirclePerson {
  const CirclePerson({
    required this.userId,
    required this.name,
    required this.role,
    this.memberId,
  });

  factory CirclePerson.fromJson(Map<String, dynamic> json) => CirclePerson(
    userId: json['user_id'] as String,
    name: json['name'] as String,
    role: json['role'] as String,
    memberId: json['family_member_id'] as String?,
  );

  final String userId;
  final String name;
  final String role;

  /// Whose own phone this is.
  final String? memberId;
}

class Invitation {
  const Invitation({
    required this.id,
    required this.role,
    required this.expiresAt,
    this.memberId,
    this.code,
  });

  factory Invitation.fromJson(Map<String, dynamic> json) => Invitation(
    id: json['id'] as String,
    role: json['role'] as String,
    memberId: json['family_member_id'] as String?,
    expiresAt: DateTime.parse(json['expires_at'] as String).toUtc(),
    code: json['code'] as String?,
  );

  final String id;
  final String role;
  final String? memberId;
  final DateTime expiresAt;

  /// Known only at the moment it is made.
  final String? code;
}

/// What a person sees before they agree to join.
class InvitationPreview {
  const InvitationPreview({
    required this.familyName,
    required this.invitedBy,
    required this.role,
    required this.people,
    required this.seenBy,
  });

  factory InvitationPreview.fromJson(Map<String, dynamic> json) =>
      InvitationPreview(
        familyName: json['family_name'] as String,
        invitedBy: json['invited_by_name'] as String,
        role: json['role'] as String,
        people: List<String>.from(json['people'] as List),
        seenBy: List<String>.from(json['seen_by'] as List),
      );

  final String familyName;
  final String invitedBy;
  final String role;

  /// Whose records are shared.
  final List<String> people;

  /// Who can see them.
  final List<String> seenBy;

  bool get isOwnPhone => role == 'self';
}
