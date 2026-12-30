import 'package:cloud_firestore/cloud_firestore.dart';

class AttendanceRepository {
  AttendanceRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _attendance(String orgId) =>
      _firestore.collection('organizations').doc(orgId).collection('attendance');

  static String dateKeyFor(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Stream<QuerySnapshot<Map<String, dynamic>>> watchDailyAttendance(
    String orgId,
    String dateKey,
  ) =>
      _attendance(orgId).where('dateKey', isEqualTo: dateKey).snapshots();

  Future<void> checkIn({
    required String orgId,
    required String employeeId,
    required String employeeName,
    required String dateKey,
    required String recordedBy,
    String? employeeUid,
  }) async {
    final recordId = '${dateKey}_${employeeId}';
    final recordRef = _attendance(orgId).doc(recordId);

    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(recordRef);
      if (existing.exists) {
        throw StateError('تم تسجيل حضور هذا الموظف اليوم بالفعل.');
      }
      transaction.set(recordRef, {
        'employeeId': employeeId,
        'employeeName': employeeName,
        'dateKey': dateKey,
        'checkInAt': FieldValue.serverTimestamp(),
        'checkOutAt': null,
        'recordedBy': recordedBy,
        if (employeeUid != null && employeeUid.isNotEmpty) 'uid': employeeUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> checkOut({
    required String orgId,
    required String employeeId,
    required String dateKey,
  }) {
    final recordId = '${dateKey}_${employeeId}';
    return _attendance(orgId).doc(recordId).update({
      'checkOutAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
