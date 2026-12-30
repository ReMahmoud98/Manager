import 'package:cloud_firestore/cloud_firestore.dart';

class EmployeeRepository {
  EmployeeRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _employees(String orgId) =>
      _firestore.collection('organizations').doc(orgId).collection('employees');

  Stream<QuerySnapshot<Map<String, dynamic>>> watchEmployees(String orgId) =>
      _employees(orgId).snapshots();

  Future<void> createEmployee({
    required String orgId,
    required String fullName,
    required String phone,
    required String jobTitle,
  }) async {
    await _employees(orgId).add({
      'fullName': fullName.trim(),
      'phone': phone.trim(),
      'jobTitle': jobTitle.trim(),
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateEmployee({
    required String orgId,
    required String employeeId,
    required String fullName,
    required String phone,
    required String jobTitle,
  }) async {
    final employeeRef = _employees(orgId).doc(employeeId);
    final memberCollection =
        _firestore.collection('organizations').doc(orgId).collection('members');

    await _firestore.runTransaction((transaction) async {
      final employeeSnapshot = await transaction.get(employeeRef);
      if (!employeeSnapshot.exists) {
        throw StateError('سجل الموظف غير موجود.');
      }

      final employeeUid = employeeSnapshot.data()?['uid'];
      DocumentReference<Map<String, dynamic>>? memberRef;
      DocumentSnapshot<Map<String, dynamic>>? memberSnapshot;
      if (employeeUid is String && employeeUid.isNotEmpty) {
        memberRef = memberCollection.doc(employeeUid);
        memberSnapshot = await transaction.get(memberRef);
      }

      transaction.update(employeeRef, {
        'fullName': fullName.trim(),
        'phone': phone.trim(),
        'jobTitle': jobTitle.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (memberRef != null && memberSnapshot!.exists) {
        transaction.update(memberRef!, {
          'displayName': fullName.trim(),
        });
      }
    });
  }

  Future<void> setEmployeeActive({
    required String orgId,
    required String employeeId,
    required bool active,
  }) async {
    final employeeRef = _employees(orgId).doc(employeeId);
    final memberCollection =
        _firestore.collection('organizations').doc(orgId).collection('members');

    await _firestore.runTransaction((transaction) async {
      final employeeSnapshot = await transaction.get(employeeRef);
      if (!employeeSnapshot.exists) {
        throw StateError('سجل الموظف غير موجود.');
      }

      final employeeUid = employeeSnapshot.data()?['uid'];
      DocumentReference<Map<String, dynamic>>? memberRef;
      DocumentSnapshot<Map<String, dynamic>>? memberSnapshot;
      if (employeeUid is String && employeeUid.isNotEmpty) {
        memberRef = memberCollection.doc(employeeUid);
        memberSnapshot = await transaction.get(memberRef);
      }

      transaction.update(employeeRef, {
        'active': active,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (memberRef != null && memberSnapshot!.exists) {
        transaction.update(memberRef!, {
          'status': active ? 'active' : 'inactive',
        });
      }
    });
  }

  Future<void> deleteEmployee({
    required String orgId,
    required String employeeId,
  }) async {
    final employeeRef = _employees(orgId).doc(employeeId);
    final memberCollection =
        _firestore.collection('organizations').doc(orgId).collection('members');

    await _firestore.runTransaction((transaction) async {
      final employeeSnapshot = await transaction.get(employeeRef);
      if (!employeeSnapshot.exists) {
        throw StateError('سجل الموظف غير موجود.');
      }

      final employeeUid = employeeSnapshot.data()?['uid'];
      DocumentReference<Map<String, dynamic>>? memberRef;
      DocumentSnapshot<Map<String, dynamic>>? memberSnapshot;
      if (employeeUid is String && employeeUid.isNotEmpty) {
        memberRef = memberCollection.doc(employeeUid);
        memberSnapshot = await transaction.get(memberRef);
      }

      transaction.delete(employeeRef);
      if (memberRef != null && memberSnapshot!.exists) {
        transaction.update(memberRef, {'status': 'inactive'});
      }
    });
  }
}
