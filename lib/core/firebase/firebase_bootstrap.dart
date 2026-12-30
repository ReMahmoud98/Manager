import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase setup for the Android and Apple app registrations.
class FirebaseBootstrap {
  static bool _configured = false;
  static bool get isConfigured => _configured;
  static String? initializationError;

  static Future<void> initialize() async {
    if (_configured) return;

    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: 'AIzaSyCTp3IBw7uBRsH9kkXcE-KIygrwjeAFtU8',
            appId: '1:716659310625:android:3d32b88b515a2da25ea360',
            messagingSenderId: '716659310625',
            projectId: 'manager-acfaf',
            storageBucket: 'manager-acfaf.firebasestorage.app',
          ),
        );
        _configured = true;
      } else if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS) {
        // iOS needs the Firebase app's GoogleService-Info.plist in Runner.
        await Firebase.initializeApp();
        _configured = true;
      } else if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.windows) {
        initializationError =
            'واجهة Windows جاهزة، لكن اتصال Firebase الإنتاجي يحتاج جسر خدمات موثوقًا؛ دعم Windows الحالي في FlutterFire تجريبي.';
      } else {
        initializationError =
            'لم تُضف إعدادات Firebase لهذه المنصة بعد.';
      }
    } catch (error) {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        initializationError =
            'أضف ملف GoogleService-Info.plist لتطبيق iOS داخل Runner في Xcode.';
      } else {
        initializationError = error.toString();
      }
      _configured = false;
    }
  }
}
