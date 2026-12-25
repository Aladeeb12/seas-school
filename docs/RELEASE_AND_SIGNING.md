# سياسة الهوية والإصدارات

## Android
- applicationId المعتمد: `edu.seas.seas_mobile`.
- الإصدار التأسيسي في هذا المستودع: `1.0.0+1`.
- شهادة Release خاصة وثابتة تنشأ مرة واحدة وتحفظ خارج Git.
- نسخة احتياطية مشفرة من keystore لدى مالك المنتج.
- GitHub Secrets المطلوبة: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
- لا تنشر Release إذا لم تكن الشهادة مهيأة.
- اختبار التحديث يثبت APK الأساسي ثم الأحدث عبر `adb install -r` ويفحص بقاء البيانات المحلية.
- لا تغيّر applicationId أو الشهادة بعد الإصدار الرسمي الأول.

## Windows
- AppId في Inno Setup ثابت.
- اسم الناشر ومسار التثبيت ثابتان.
- المثبت يحدث الملفات في مجلد البرنامج نفسه.
- Drift والمرفقات والإعدادات تحفظ في Application Support/LocalAppData خارج مجلد التثبيت.
- اختبار التحديث يثبت النسخة السابقة ثم المثبت التالي ويتحقق من بقاء البيانات.

Debug للتطوير فقط. Release موقّع للمستخدمين. لا تستخدم مفتاح Debug في قناة رسمية، ولا تحفظ الأسرار في الملفات أو مخرجات Actions.
