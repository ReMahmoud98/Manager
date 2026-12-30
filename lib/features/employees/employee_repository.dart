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
  }) {
    return _employees(orgId).doc(employeeId).update({
      'fullName': fullName.trim(),
      'phone': phone.trim(),
      'jobTitle': jobTitle.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setEmployeeActive({
    required String orgId,
    required String employeeId,
    required bool active,
  }) {
    return _employees(orgId).doc(employeeId).update({
      'active': active,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteEmployee({
    required String orgId,
    required String employeeId,
  }) {
    return _employees(orgId).doc(employeeId).delete();
  }
}
