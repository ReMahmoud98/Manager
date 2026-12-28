import 'package:firebase_core/firebase_core.dart';

class FirebaseBootstrap {
  static bool get isConfigured => Firebase.apps.isNotEmpty;

  static Future<void> initialize() async {
    // Add the platform configuration with FlutterFire CLI before enabling Firebase.
    // Keeping initialization optional allows the UI shell to run before project credentials exist.
    if (Firebase.apps.isEmpty) {
      try {
        await Firebase.initializeApp();
      } on FirebaseException {
        // Firebase is not configured on this checkout yet.
      }
    }
  }
}
