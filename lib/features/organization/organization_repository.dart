import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class OrganizationRepository {
  OrganizationRepository(this._firestore);

  final FirebaseFirestore _firestore;

  /// Creates the first organization owned by the signed-in account.
  ///
  /// The authenticated UID is used as the organization document ID so the
  /// setup can safely resume if the app is interrupted between writes.
  Future<void> createOwnerOrganization({
    required User user,
    required String organizationName,
    required String displayName,
  }) async {
    final uid = user.uid;
    final organizationRef = _firestore.collection('organizations').doc(uid);
    final memberRef = organizationRef.collection('members').doc(uid);
    final profileRef = _firestore.collection('users').doc(uid);

    final organizationSnapshot = await organizationRef.get();
    if (organizationSnapshot.exists) {
      final existingOwner = organizationSnapshot.data()?['ownerUid'];
      if (existingOwner != uid) {
        throw StateError('تعذر استخدام معرّف المؤسسة لهذا الحساب.');
      }
    } else {
      await organizationRef.set({
        'name': organizationName.trim(),
        'ownerUid': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    final memberSnapshot = await memberRef.get();
    if (!memberSnapshot.exists) {
      await memberRef.set({
        'uid': uid,
        'email': user.email ?? '',
        'displayName': displayName.trim(),
        'role': 'owner',
        'status': 'active',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } else if (memberSnapshot.data()?['role'] != 'owner') {
      throw StateError('الحساب لديه عضوية لا تسمح بإنشاء مؤسسة جديدة.');
    }

    final profileSnapshot = await profileRef.get();
    if (!profileSnapshot.exists) {
      await profileRef.set({
        'orgId': uid,
        'displayName': displayName.trim(),
        'email': user.email ?? '',
        'role': 'owner',
      });
    } else if (profileSnapshot.data()?['orgId'] != uid) {
      throw StateError('الحساب مرتبط بمؤسسة أخرى بالفعل.');
    }
  }
}
