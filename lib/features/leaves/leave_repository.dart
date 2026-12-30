import 'package:cloud_firestore/cloud_firestore.dart';

class LeaveRepository {
  LeaveRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _leaves(String orgId) =>
      _firestore.collection('organizations').doc(orgId).collection('leaves');

  Stream<QuerySnapshot<Map<String, dynamic>>> watchRequests({
    required String orgId,
    required bool canReview,
    required String uid,
  }) {
    final collection = _leaves(orgId);
    return canReview
        ? collection.snapshots()
        : collection.where('uid', isEqualTo: uid).snapshots();
  }

  Future<void> submitRequest({
    required String orgId,
    required String uid,
    required String employeeName,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
  }) {
    return _leaves(orgId).add({
      'uid': uid,
      'employeeName': employeeName,
      'startDate': Timestamp.fromDate(
        DateTime(startDate.year, startDate.month, startDate.day),
      ),
      'endDate': Timestamp.fromDate(
        DateTime(endDate.year, endDate.month, endDate.day),
      ),
      'reason': reason.trim(),
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> reviewRequest({
    required String orgId,
    required String requestId,
    required String reviewerUid,
    required String status,
  }) {
    if (!['approved', 'rejected'].contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    return _leaves(orgId).doc(requestId).update({
      'status': status,
      'reviewedBy': reviewerUid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
