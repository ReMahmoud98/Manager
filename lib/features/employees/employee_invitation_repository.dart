import 'package:cloud_functions/cloud_functions.dart';

class EmployeeInvitationRepository {
  EmployeeInvitationRepository(this._functions);

  final FirebaseFunctions _functions;

  Future<void> revokeInvite({
    required String orgId,
    required String email,
  }) async {
    await _functions.httpsCallable('revokeEmployeeInvite').call({
      'orgId': orgId,
      'email': email.trim().toLowerCase(),
    });
  }

  Future<String> createInvite({
    required String orgId,
    required String email,
    required String fullName,
    required String phone,
    required String jobTitle,
  }) async {
    final callable = _functions.httpsCallable('createEmployeeInvite');
    final response = await callable.call({
      'orgId': orgId,
      'email': email.trim().toLowerCase(),
      'fullName': fullName.trim(),
      'phone': phone.trim(),
      'jobTitle': jobTitle.trim(),
    });

    final data = response.data;
    if (data is! Map || data['inviteCode'] is! String) {
      throw StateError('استجابة الدعوة من الخادم غير مكتملة.');
    }
    return data['inviteCode'] as String;
  }
}
