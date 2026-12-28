# إعداد Firebase

هذا المستودع يحتوي الآن على الهيكل الأولي للتطبيق، ولم يتم ربطه بمشروع Firebase فعلي بعد.

## المطلوب عند تجهيز مشروع Firebase

1. إنشاء Firebase project خاص بالمؤسسة.
2. تسجيل تطبيقات Android وiOS والويب، وإعداد تطبيق Windows عند الحاجة.
3. تشغيل FlutterFire CLI محلياً لتوليد `lib/firebase_options.dart`.
4. تهيئة Firebase في `main.dart` باستخدام `DefaultFirebaseOptions.currentPlatform`.
5. تفعيل Authentication وCloud Firestore وStorage وCloud Messaging.
6. إضافة قواعد Firestore وStorage التي تعزل بيانات كل مؤسسة وتتحقق من الأدوار على الخادم.

لا تضع مفاتيح service account أو ملفات التوقيع أو كلمات المرور داخل Git. استخدم GitHub Actions Secrets وملفات إعداد آمنة.
