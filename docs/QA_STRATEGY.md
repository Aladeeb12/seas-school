# استراتيجية الجودة والاختبار

1. Unit لسياسات النطاق والتحقق والحسابات.
2. Widget لحالات الواجهة والتفاعل والوصول.
3. Repository لـ Drift وOutbox وخرائط الأخطاء.
4. Database للقيود وRLS والترحيلات.
5. API integration لهوية المؤسسة والعضوية والصلاحيات.
6. End-to-end لرحلة الطالب والمعلم والامتحان والرسوم والنتيجة.
7. Platform لبناء Android واختبار التحديث وWindows Installer.
8. Recovery لاستعادة نسخة احتياطية والتحقق من Outbox.

## بوابات الإصدار
- تنسيق وتحليل Dart وتوليد Drift.
- جميع اختبارات Flutter.
- Ruff وPytest.
- Supabase migrations واختبارات RLS في قاعدة محلية معزولة.
- فحص التبعيات والأسرار وCodeQL وملفات Actions.
- Android debug build على كل PR؛ Release signed فقط عند توفر الأسرار وعلى tag.
- Windows release build واختبار تثبيت/ترقية.
- حفظ artifacts مع commit SHA.

كل job يجب أن يكتمل بنجاح وعلى نفس commit. الوظائف الملغاة أو المتخطاة ليست نجاحاً. الاختبار الذي لم يصل إلى assertions ليس نجاحاً. لا تُخفض شروط الاختبارات لإزالة فشل.
