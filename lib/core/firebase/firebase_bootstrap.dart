import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Android configuration for the Manager Firebase project.
class FirebaseBootstrap {
  static bool get isConfigured => Firebase.apps.isNotEmpty;
  static String? initializationError;

  static Future<void> initialize() async {
    if (isConfigured) return;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: 'AIzaSyCTp3IBw7uBRsH9kkXcE-KIygrwjeAFtU8',
            appId: '1:716659310625:android:3d32b88b515a2da25ea360',
            messagingSenderId: '716659310625',
            projectId: 'manager-acfaf',
            storageBucket: 'manager-acfaf.firebasestorage.app',
          ),
        );
      } on FirebaseException catch (error) {
        // Keep the app shell available so the setup failure can be displayed.
        initializationError = error.message ?? error.code;
      }
    }
    // Other platforms require their own Firebase app registration.
  }
}
