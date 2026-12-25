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
| POST | `/api/v1/auth/login` | تسجيل الدخول |
| POST | `/api/v1/auth/refresh` | تدوير رمز التجديد وإصدار Access Token جديد |
| POST | `/api/v1/auth/logout` | إبطال الجلسة الحالية |
| GET | `/api/v1/auth/me` | هوية المستخدم وعضوياته الفعالة |
| GET | `/api/v1/institutions/{institution_id}/context` | سياق المؤسسة بعد التحقق من العضوية |

أرسل Access Token عبر `Authorization: Bearer <token>`. رمز التجديد opaque وعشوائي، ويُخزّن على الخادم كبصمة SHA-256 فقط. كل تجديد يستبدل الرمز السابق؛ إعادة استخدام الرمز القديم مرفوضة. إبطال الجلسة يمنع استخدام Access Token المرتبط بها أيضاً.

## حدود هذه المرحلة

- لا توجد بعد دعوات للمستخدمين أو استعادة كلمة المرور أو MFA أو تحديد معدل المحاولات.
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
