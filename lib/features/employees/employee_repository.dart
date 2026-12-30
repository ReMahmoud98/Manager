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
}
