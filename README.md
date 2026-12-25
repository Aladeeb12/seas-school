# SEAS School

**نظام إدارة تعليمية متكامل** للمؤسسات التعليمية، يجمع الإدارة الأكاديمية وشؤون الطلاب والمعلمين والرسوم والحضور والامتحانات والتصحيح الآلي OMR والتقارير والتواصل في منصة واحدة.

هذا مستودع تطوير مستقل عن [SEAS القديم](https://github.com/Aladeeb12/SEAS). لا يغيّر هذا المشروع مستودع SEAS القديم أو قواعد إنتاجه.

## الهدف

- تطبيق Flutter موحد لـ Android وWindows.
- Cloud SaaS باستخدام Supabase.
- نسخة Self-Hosted باستخدام FastAPI وPostgreSQL وDocker.
- قاعدة محلية Drift/SQLite وOutbox للمزامنة والعمل دون إنترنت.
- عزل المؤسسات والصلاحيات على مستوى الخادم وقاعدة البيانات.
- تحديثات آمنة تحفظ قاعدة البيانات المحلية والمرفقات.

## ابدأ من هنا

- [رؤية المنتج](docs/PRODUCT_VISION.md)
- [المعمارية](docs/ARCHITECTURE.md)
- [مصفوفة الأدوار](docs/ROLE_MATRIX.md)
- [معايير القبول](docs/ACCEPTANCE_CRITERIA.md)
- [خطة التنفيذ](docs/PROJECT_PLAN.md)
- [حالة التنفيذ الفعلية](docs/IMPLEMENTATION_STATUS.md)
- [استراتيجية الجودة](docs/QA_STRATEGY.md)
- [العمل دون اتصال والمزامنة](docs/OFFLINE_SYNC.md)
- [التوقيع والتحديث](docs/RELEASE_AND_SIGNING.md)
- [أمان GitHub](docs/GITHUB_SECURITY.md)

## هيكل المستودع

| المسار | المحتوى |
|---|---|
| `mobile/` | تطبيق Flutter ومكونات Android/Windows التي يولدها Flutter عند البناء |
| `backend/` | FastAPI Modular Monolith للنسخة المستضافة ذاتياً |
| `supabase/` | إعداد Supabase وترحيلات PostgreSQL وRLS واختبارات قاعدة البيانات |
| `infra/` | Docker Compose وإعدادات التشغيل المحلي |
| `installer/` | إعداد مثبت Windows |
| `docs/` | الرؤية والمعمارية والمتطلبات وخطة الاختبار والتشغيل |
| `.github/workflows/` | CI وفحوص الأمان وبناء التطبيقات |

## تشغيل نسخة Flutter

يتطلب Flutter SDK وDart SDK المتوافقين مع `mobile/pubspec.yaml`.

```bash
cd mobile
flutter create --platforms=android,windows --project-name seas_mobile --org edu.seas .
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --fatal-infos
flutter test
```

هوية Android المعتمدة: `edu.seas.seas_mobile`.

للدخول السحابي محلياً، استخدم مفتاح Supabase العام فقط:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

لا تضع `service_role` أو أي سر خادمي في التطبيق.

## تشغيل Self-Hosted API

```bash
cd backend
python -m venv .venv
# فعّل البيئة الافتراضية
pip install -e ".[dev]"
uvicorn app.main:app --reload
```

ثم جرّب `/api/v1/health`. حالة `/api/v1/ready` تبقى غير جاهزة حتى يضاف فحص اتصال قاعدة البيانات.

## تشغيل PostgreSQL وAPI عبر Docker

```bash
cp infra/.env.example infra/.env
# غيّر POSTGRES_PASSWORD وDATABASE_URL قبل التشغيل
docker compose --env-file infra/.env -f infra/docker-compose.yml up --build
```

هذه الحزمة Self-Hosted الأولية تشغل PostgreSQL وAPI الأساسي. ترحيلات Supabase الحالية تعتمد على مخطط Auth الخاص بـ Supabase، ولا تُطبق تلقائياً على PostgreSQL مستقل حتى ننشئ ترحيلات self-hosted مطابقة.

## حالة المشروع

هذا الفرع يحتوي على **تأسيس معماري وتقني قابل للبناء والتوسعة**، وليس بعد نظاماً تشغيلياً كاملاً. بعض شاشات الوحدات ما زالت تعرض بوضوح أنها قيد التنفيذ، ولا توجد بيانات مدرسية وهمية لإيهام المستخدم باكتمال الوظائف. راجع [حالة التنفيذ](docs/IMPLEMENTATION_STATUS.md).

## التطوير

اعمل على فرع مستقل وافتح Pull Request. لا تدمج قبل نجاح الاختبارات ومراجعة الأمان والبيانات. راجع [CONTRIBUTING.md](CONTRIBUTING.md) و[SECURITY.md](SECURITY.md).
