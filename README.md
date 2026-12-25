# SEAS School

**نظام إدارة تعليمية متكامل** للمؤسسات التعليمية، مع OMR كوحدة متخصصة ضمن المنصة، وليس المنتج بأكمله.

هذا مستودع مستقل عن مشروع SEAS OMR السابق. التطوير يجري على فرع تأسيس مستقل، وطلب الدمج مفتوح للمراجعة فقط؛ لا يتم دمج التغييرات تلقائياً في `main`.

## المنتج

SEAS School يستهدف إدارة دورة المؤسسة التعليمية: المؤسسات والفروع والسنوات الدراسية والهيكل الأكاديمي والطلاب وأولياء الأمور والمعلمين والرسوم والحضور والواجبات والامتحانات والنتائج والتصحيح الآلي والتقارير والإشعارات.

## البنية

- `mobile/`: Flutter Android وWindows، Arabic-first RTL.
- `supabase/`: مخطط PostgreSQL للسحابة، RLS، وظائف RPC، واختبارات العزل.
- `backend/`: FastAPI modular monolith + SQLAlchemy + Alembic للخادم المستقل.
- `infra/`: Docker Compose وPostgreSQL.
- `installer/`: هوية مثبت Windows.
- `.github/workflows/`: فحوص Flutter وAndroid وWindows وSupabase وBackend وCodeQL وTrivy وDependency Review وScorecard.
- `docs/`: الرؤية والمعمارية ومصفوفة الأدوار ومعايير القبول والأمان والعمل دون إنترنت والتحديث.

## التشغيل المحلي

### Flutter
```bash
cd mobile
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

### Supabase المحلي
```bash
supabase start
supabase db reset
```

### Self-Hosted API
```bash
cp infra/.env.example infra/.env
# عدّل كلمات المرور والمفاتيح قبل التشغيل
docker compose --env-file infra/.env -f infra/docker-compose.yml up --build -d
```

الخادم يشغّل ترحيلات Alembic قبل بدء API. أول مدير منصة يُنشأ مرة واحدة عبر `POST /api/v1/auth/bootstrap` باستخدام ترويسة `X-Bootstrap-Token`. بعد ذلك استخدم `POST /api/v1/auth/login`.

للتشغيل دون Docker:
```bash
cd backend
pip install -e ".[dev]"
alembic upgrade head
uvicorn app.main:app --reload
```

## الحالة الحالية

هذا المستودع يمثل أساساً قابلاً للبناء والاختبار والتوسعة، وليس ادعاءً بأن جميع وظائف المنتج التجاري مكتملة. توجد حالياً رحلة أولية لتسجيل الطالب في السحابة وSelf-Hosted، وتعمل بقية الوحدات تدريجياً عبر مراحل.

راجع [حالة التنفيذ](docs/IMPLEMENTATION_STATUS.md) لمعرفة ما تم تنفيذه وما اختُبر وما لا يزال متبقياً. لا تُعتبر الشاشة أو الجدول مكتملين لمجرد وجودهما؛ معيار الاكتمال هو رحلة استخدام من الواجهة إلى الخدمة وقاعدة البيانات مع اختبار آمن.

## الأمان والإصدارات

- لا ترفع أسرار Supabase أو JWT أو كلمات مرور PostgreSQL أو ملفات Android keystore إلى Git.
- إعداد Android Release يتطلب GitHub Secrets كما في [دليل التوقيع](docs/RELEASE_AND_SIGNING.md).
- فعّل Secret Scanning وPush Protection وحماية فرع `main` من إعدادات GitHub.
- لا تستخدم بيانات طلاب حقيقية في الاختبارات أو لقطات الشاشة.
- لا تدمج Pull Request قبل نجاح جميع الفحوص ومراجعة RLS والترقيات واختبارات التثبيت واستعادة البيانات.

## المساهمة

راجع [CONTRIBUTING.md](CONTRIBUTING.md) و[SECURITY.md](SECURITY.md).
