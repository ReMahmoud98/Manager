import 'package:cloud_firestore/cloud_firestore.dart';

class ExpenseRepository {
  ExpenseRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _expenses(String orgId) =>
      _firestore.collection('organizations').doc(orgId).collection('expenses');

  Stream<QuerySnapshot<Map<String, dynamic>>> watchExpenses(String orgId) =>
      _expenses(orgId).snapshots();

  Future<void> createExpense({
    required String orgId,
    required String title,
    required String category,
    required double amount,
    required DateTime expenseDate,
    required String note,
    required String createdBy,
  }) {
    return _expenses(orgId).add({
      'title': title.trim(),
      'category': category,
      'amount': amount,
      'expenseDate': Timestamp.fromDate(
        DateTime(expenseDate.year, expenseDate.month, expenseDate.day),
      ),
      'note': note.trim(),
      'createdBy': createdBy,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateExpense({
    required String orgId,
    required String expenseId,
    required String title,
    required String category,
    required double amount,
    required DateTime expenseDate,
    required String note,
  }) {
    return _expenses(orgId).doc(expenseId).update({
      'title': title.trim(),
      'category': category,
      'amount': amount,
      'expenseDate': Timestamp.fromDate(
        DateTime(expenseDate.year, expenseDate.month, expenseDate.day),
      ),
      'note': note.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteExpense({
    required String orgId,
    required String expenseId,
  }) =>
      _expenses(orgId).doc(expenseId).delete();
}
