# تشغيل SEAS School Self-Hosted

هذا الدليل يشغّل أساس API المحلي وقاعدة PostgreSQL. لا يعني أن جميع وحدات المنتج أو مزامنة Flutter تعمل عبر FastAPI حتى الآن؛ تكامل `BackendGateway` ما زال ضمن الأعمال المتبقية.

## المتطلبات

- Docker Engine وDocker Compose v2.
- Python 3.12 إذا كنت ستشغل API خارج Docker.
- قيمة سرية مستقلة لكلمة مرور PostgreSQL، وJWT، ورمز التهيئة الأولية.

## إعداد الأسرار وتشغيل الحاويات

من جذر المستودع:

```bash
cp infra/.env.example infra/.env
```

استبدل القيم التجريبية في `infra/.env`. أنشئ على الأقل JWT secret ورمز bootstrap بقيم عشوائية مختلفة:

```bash
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

لا تستخدم القيمة نفسها لكلمة مرور قاعدة البيانات وJWT وBootstrap. في الإنتاج اضبط `ENVIRONMENT=production`، واستخدم JWT secret فريداً لا يقل عن 48 حرفاً.

شغّل الخدمة:

```bash
docker compose --env-file infra/.env -f infra/docker-compose.yml up --build -d
docker compose --env-file infra/.env -f infra/docker-compose.yml ps
```

تُطبّق الحاوية ترحيلات Alembic قبل تشغيل Uvicorn. افحص الجاهزية:

```bash
curl http://localhost:8000/api/v1/ready
```

## إنشاء المؤسسة ومديرها الأول

تُنفّذ هذه العملية مرة واحدة فقط بعد تهيئة قاعدة البيانات. أرسل رمز `BOOTSTRAP_TOKEN` في الترويسة السرية، ولا تضعه في تطبيق الهاتف أو المتصفح:

```bash
curl -X POST http://localhost:8000/api/v1/auth/bootstrap \
  -H "Content-Type: application/json" \
  -H "X-Bootstrap-Token: REPLACE_WITH_BOOTSTRAP_TOKEN" \
  -d '{
    "institution_name": "مدرسة المثال",
    "institution_slug": "example-school",
    "admin_email": "admin@example.com",
    "admin_full_name": "مدير المؤسسة",
    "password": "REPLACE_WITH_A_LONG_UNIQUE_PASSWORD"
  }'
```

تُنشأ المؤسسة والمستخدم والعضوية والجلسة في معاملة واحدة. يُغلق مسار التهيئة بعد نجاح العملية. استجابة التهيئة تحتوي على Access Token وRefresh Token؛ احتفظ بهما في مخزن آمن ولا تسجلهما في سجلات التطبيق.

## نقاط API الحالية

| Method | Endpoint | الغرض |
|---|---|---|
| GET | `/api/v1/health` | فحص بقاء العملية |
| GET | `/api/v1/ready` | التحقق من اتصال قاعدة البيانات |
| POST | `/api/v1/auth/bootstrap` | إنشاء المؤسسة والمدير الأول مرة واحدة |
| POST | `/api/v1/auth/login` | تسجيل الدخول مع تحديد المحاولات الخاطئة |
| POST | `/api/v1/auth/refresh` | تدوير رمز التجديد وإصدار Access Token جديد |
| POST | `/api/v1/auth/logout` | إبطال الجلسة الحالية |
| POST | `/api/v1/auth/logout-all` | إبطال جميع جلسات المستخدم النشطة |
| GET | `/api/v1/auth/me` | هوية المستخدم وعضوياته الفعالة |
| GET | `/api/v1/institutions/{institution_id}/context` | سياق المؤسسة بعد التحقق من العضوية |
| GET | `/api/v1/institutions/{institution_id}/members` | قائمة أعضاء المؤسسة لمدير المؤسسة |
| POST | `/api/v1/institutions/{institution_id}/members` | ربط حساب موجود أو إعادة تفعيل عضويته |
| PATCH | `/api/v1/institutions/{institution_id}/members/{membership_id}` | تغيير دور العضوية أو حالتها مع حماية آخر مدير |
| GET | `/api/v1/institutions/{institution_id}/invitations` | عرض الدعوات المعلقة |
| GET | `/api/v1/institutions/{institution_id}/audit-events` | سجل الأحداث الإدارية للمؤسسة، حتى 100 حدث بالطلب |
| POST | `/api/v1/institutions/{institution_id}/invitations` | إنشاء دعوة جديدة وإرجاع رمزها مرة واحدة |
| DELETE | `/api/v1/institutions/{institution_id}/invitations/{invitation_id}` | إلغاء دعوة معلقة |
| POST | `/api/v1/auth/invitations/accept` | قبول الدعوة وإنشاء الحساب والعضوية |

أرسل Access Token عبر `Authorization: Bearer <token>`. رمز التجديد opaque وعشوائي، ويُخزّن على الخادم كبصمة SHA-256 فقط. يقيّد مسار الدخول المحاولات بحسب البريد وعنوان المصدر في قاعدة البيانات، ويعيد HTTP 429 مع `Retry-After` عند تجاوز الحد؛ القيم الافتراضية خمس محاولات لكل بريد و25 لمحاولات عنوان المصدر خلال 15 دقيقة مع قفل مؤقت 15 دقيقة. الخادم لا يثق تلقائياً بترويسات `X-Forwarded-For`؛ عند وضع Reverse Proxy يجب ضبط شبكة الوكيل بحيث لا يشارك المستخدمون عنواناً داخلياً واحداً في احتساب الحد، وعدم السماح للعميل بتزوير عنوان المصدر. كل تجديد يستبدل الرمز السابق؛ إعادة استخدام الرمز القديم مرفوضة. إبطال الجلسة يمنع استخدام Access Token المرتبط بها أيضاً. استخدم `/api/v1/auth/logout-all` لإبطال كل جلسات الحساب على الأجهزة الأخرى والحالية.

## إدارة المستخدمين والدعوات

يتطلب عرض الأعضاء وربط حساب موجود وإدارة العضويات وإنشاء/إلغاء الدعوات صلاحية `institution_admin` ضمن المؤسسة نفسها. يمنع الخادم إزالة آخر مدير مؤسسة فعّال أو خفض دوره، ويقفل صف المؤسسة داخل المعاملة لمنع تجاوز القاعدة عبر طلبات متزامنة.

يسجل الخادم إنشاء المؤسسة وقبول الدعوة وإنشاء/إعادة تفعيل العضوية وتغيير الدور/الحالة وإنشاء/إلغاء الدعوة في `audit_events` ضمن معاملة العملية ذاتها. يمكن لمسؤول المؤسسة قراءة آخر الأحداث عبر `/audit-events`؛ لا تتضمن التفاصيل كلمات مرور أو رموز دعوات أو Access/Refresh tokens.

عند إنشاء دعوة، يعيد الخادم الرمز السري مرة واحدة فقط ويحفظ بصمته SHA-256. انقل الرمز إلى الشخص المدعو عبر قناة آمنة خارج النظام حالياً؛ لا توجد خدمة بريد إلكتروني مرتبطة بهذه النسخة. يقبل `/auth/invitations/accept` الرمز مرة واحدة فقط، ويرفض البريد المختلف والرمز المنتهي أو الملغى أو المعاد استخدامه. أنشئ كلمة مرور طويلة وفريدة عند قبول الدعوة.

## حدود هذه المرحلة

- سجل التدقيق المحلي يغطي حالياً إنشاء المؤسسة والدعوات والعضويات، وليس جميع عمليات النظام. لا توجد بعد سياسة تصدير/احتفاظ/تنبيه أو سجل شامل لكل الوحدات.
- لا يوجد إرسال بريد إلكتروني للدعوات، ولا استعادة كلمة المرور أو MFA أو إدارة الأجهزة والجلسات؛ يتم تسليم رمز الدعوة خارج النظام بصورة آمنة.
- لا توجد بعد واجهات CRUD لبقية الوحدات على FastAPI.
- دالة الصلاحيات المركزية جاهزة للاستخدام، لكن يجب على كل endpoint نطاقي طلب الصلاحية المناسبة قبل تنفيذ أي قراءة أو كتابة.
- لا يتصل تطبيق Flutter بهذا المسار بعد؛ ما زالت الشاشات السحابية تعتمد على Supabase مباشرة حتى يُنفذ BackendGateway.
- لا تستخدم هذا الإصدار لاستضافة بيانات مدرسية حقيقية قبل اكتمال RBAC لجميع المسارات ومراجعة الأمان والنسخ الاحتياطي والاستعادة.

## التحقق من المخطط والاختبارات

من مجلد `backend`:

```bash
pip install -e ".[dev]"
alembic upgrade head
alembic current
ruff check .
ruff format --check .
pytest --cov=app --cov-report=term-missing
```
