import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads everything again after a change that was made on another phone, or
/// one that decides whose records this account can see.
void reloadFamily(WidgetRef ref) => ref
  ..invalidate(circlesProvider)
  ..invalidate(familyMembersProvider)
  ..invalidate(familyMemberProvider)
  ..invalidate(memberMedicationsProvider)
  ..invalidate(waitingPrescriptionsProvider)
  ..invalidate(todayProvider);
