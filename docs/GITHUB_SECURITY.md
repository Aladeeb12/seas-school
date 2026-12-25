# إعدادات GitHub Security

الملفات داخل المستودع تجهز CodeQL وDependabot وDependency Review وOpenSSF Scorecard وTrivy. بعض خصائص GitHub تتطلب تفعيلها من إعدادات المستودع ولا يمكن تفعيلها بمجرد إضافة workflow.

## تحقق يدوياً من:
1. Settings → Security → Code security and analysis.
2. تفعيل Secret scanning وPush protection إن كانا متاحين للمستودع العام.
3. تفعيل Dependabot alerts وDependabot security updates.
4. مراجعة نتائج CodeQL في Security → Code scanning.
5. حماية الفرع الرئيسي وفرض مراجعة PR وفحوص CI المطلوبة بعد تهيئة الفريق.

لا تعتمد على تنبيه الفحص بديلاً عن تدوير أي مفتاح مكشوف. CodeQL في هذا الخط يحلل Python وGitHub Actions؛ تحليل Dart/Flutter يتم بواسطة Dart Analyzer والاختبارات، فلا تدّعِ أن CodeQL يحلل Dart.
