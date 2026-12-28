import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class SharingRepository {
  Future<List<FamilyCircle>> circles();

  /// [memberId] only for the role "self": whose own phone it will be.
  Future<Invitation> invite(
    String familyId, {
    required String role,
    String? memberId,
  });
  Future<void> cancelInvitation(String familyId, String invitationId);
  Future<InvitationPreview> preview(String code);
  Future<void> accept(String code);

  /// Takes somebody out, or leaves when it is one's own account.
  Future<void> removePerson(String familyId, String userId);
  Future<void> handOver(String familyId, String userId);

  /// No [userId] switches the alert off.
  Future<void> setAlert(String memberId, {String? userId, int? afterMinutes});
}

class ApiSharingRepository implements SharingRepository {
  ApiSharingRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<FamilyCircle>> circles() async {
    final response = await _client.get<List<dynamic>>('/families');
    return [
      for (final item in response.data!)
        FamilyCircle.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<Invitation> invite(
    String familyId, {
    required String role,
    String? memberId,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/families/$familyId/invitations',
      data: {'role': role, 'family_member_id': ?memberId},
    );
    return Invitation.fromJson(response.data!);
  }

  @override
  Future<void> cancelInvitation(String familyId, String invitationId) =>
      _client.delete<void>('/families/$familyId/invitations/$invitationId');

  @override
  Future<InvitationPreview> preview(String code) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/family-invitations/preview',
      data: {'code': code},
    );
    return InvitationPreview.fromJson(response.data!);
  }

  @override
  Future<void> accept(String code) => _client.post<List<dynamic>>(
    '/family-invitations/accept',
    data: {'code': code},
  );

  @override
  Future<void> removePerson(String familyId, String userId) =>
      _client.delete<void>('/families/$familyId/people/$userId');

  @override
  Future<void> handOver(String familyId, String userId) =>
      _client.put<void>('/families/$familyId/owner', data: {'user_id': userId});

  @override
  Future<void> setAlert(String memberId, {String? userId, int? afterMinutes}) =>
      _client.put<Map<String, dynamic>>(
        '/family-members/$memberId/alert',
        data: {'user_id': userId, 'after_minutes': afterMinutes},
      );
}

final sharingRepositoryProvider = Provider<SharingRepository>(
  (ref) => ApiSharingRepository(ref.watch(apiClientProvider)),
);

final circlesProvider = FutureProvider<List<FamilyCircle>>((ref) {
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return ref.watch(sharingRepositoryProvider).circles();
});
