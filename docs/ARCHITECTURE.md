# المعمارية المستهدفة

```
Flutter Android / Windows
       |
       +-- BackendGateway
             +-- Cloud: Supabase Auth / Postgres / RLS / Edge Functions / Storage
             +-- Self-hosted: FastAPI Modular Monolith / PostgreSQL / Object Storage
       |
       +-- Local-first store: Drift / SQLite
       +-- Durable Outbox + Sync Coordinator
```

## Flutter
طبقات Presentation وApplication وDomain وData. واجهة `BackendGateway` تمنع ربط الشاشات مباشرة بمزود قاعدة البيانات. Drift مصدر القراءة المحلي، وOutbox دائم للعمليات التي تحتاج المزامنة.

## Cloud
Supabase للمصادقة وPostgreSQL وRLS والتخزين والدوال الطرفية. سياسات RLS هي خط الدفاع الفعلي عن بيانات كل مؤسسة.

## Self-hosted
FastAPI Modular Monolith مع PostgreSQL. الوحدات النطاقية تبقى منفصلة داخل تطبيق واحد لتقليل التعقيد التشغيلي في البداية.

## Offline and sync
- كل عملية محلية تحصل على UUID وidempotency key.
- تحفظ العملية في Outbox ضمن المعاملة نفسها التي تحفظ التغيير المحلي.
- ترسل دفعات قابلة لإعادة المحاولة.
- لا تُعلّم العملية كمزامنة قبل ACK موثق من الخادم.
- لا تُحل التعارضات بآخر كتابة عمياء؛ لكل نطاق سياسة موثقة.
- تغير الصلاحيات يمنع الخادم من قبول عملية جديدة حتى لو بقيت نسخة محلية قديمة.

## حدود الثقة
- Flutter عميل غير موثوق.
- قاعدة البيانات المحلية لا تمنح صلاحية.
- معرف المؤسسة القادم من العميل لا يثبت العضوية.
- لا يوضع service_role أو مفاتيح الخادم داخل APK أو EXE.
- كل كتابة حساسة تحتاج تحققاً خادمياً وتدقيقاً.
