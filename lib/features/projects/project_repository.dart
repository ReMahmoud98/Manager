import 'package:cloud_firestore/cloud_firestore.dart';

class ProjectRepository {
  ProjectRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _projects(String orgId) =>
      _firestore.collection('organizations').doc(orgId).collection('projects');

  Stream<QuerySnapshot<Map<String, dynamic>>> watchProjects(String orgId) =>
      _projects(orgId).snapshots();

  Future<void> createProject({
    required String orgId,
    required String name,
    required String location,
    required String description,
  }) {
    return _projects(orgId).add({
      'name': name.trim(),
      'location': location.trim(),
      'description': description.trim(),
      'status': 'active',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateProject({
    required String orgId,
    required String projectId,
    required String name,
    required String location,
    required String description,
  }) {
    return _projects(orgId).doc(projectId).update({
      'name': name.trim(),
      'location': location.trim(),
      'description': description.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setProjectStatus({
    required String orgId,
    required String projectId,
    required String status,
  }) {
    if (!['active', 'paused', 'completed'].contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    return _projects(orgId).doc(projectId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteProject({
    required String orgId,
    required String projectId,
  }) =>
      _projects(orgId).doc(projectId).delete();
}
