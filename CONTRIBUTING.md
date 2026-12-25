# المساهمة في SEAS School

1. لا تعمل مباشرة على `main`. افتح فرعاً واضح الاسم مثل `feat/students-module` أو `fix/tenant-isolation`.
2. اجعل كل Pull Request محدود الهدف، مع وصف المشكلة والقرار والاختبارات.
3. لا ترفع أسراراً أو كلمات مرور أو بيانات طلاب حقيقية إلى Git أو السجلات.
4. لا تعدّل اختباراً لمجرد جعله يمر؛ أثبت أولاً أن السلوك المتوقع صحيح.
5. لا تغيّر قاعدة البيانات دون migration واختبار ترقية من المخطط السابق.
6. نجاح التحليل أو البناء لا يثبت نجاح رحلة الاستخدام.
7. لا تدمج تغييرات المصادقة والصلاحيات والبيانات قبل مراجعة مستقلة.

## Flutter
```bash
cd mobile
flutter create --platforms=android,windows --project-name seas_mobile --org edu.seas .
flutter pub get
dart run build_runner build --delete-conflicting-outputs
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
```

## Self-hosted API
```bash
cd backend
python -m venv .venv
pip install -e ".[dev]"
ruff check .
ruff format --check .
pytest
```

## Supabase
```bash
supabase start
supabase db reset
psql "$DB_URL" -v ON_ERROR_STOP=1 -f tests/verify_core_invariants.sql
```

كل الاختبارات تستخدم قاعدة بيانات معزولة وبيانات اصطناعية.
