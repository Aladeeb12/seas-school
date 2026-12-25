import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import 'guardian_links_dialog.dart';

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({required this.institutionId, super.key});

  final String institutionId;

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _years = [];

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _client
            .from('student_profiles')
            .select('id,student_number,full_name,status')
            .eq('institution_id', widget.institutionId)
            .order('full_name'),
        _client
            .from('academic_years')
            .select('id,name,status')
            .eq('institution_id', widget.institutionId)
            .inFilter('status', ['planned', 'active'])
            .order('starts_on', ascending: false),
      ]);
      if (!mounted) return;
      setState(() {
        _students = List<Map<String, dynamic>>.from(results[0] as List);
        _years = List<Map<String, dynamic>>.from(results[1] as List);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل بيانات الطلاب. تحقق من الاتصال والصلاحيات ثم أعد المحاولة.';
        _loading = false;
      });
    }
  }

  Future<void> _addStudent() async {
    if (_years.isEmpty) {
      _show('لا توجد سنة دراسية مفتوحة يمكن التسجيل فيها.');
      return;
    }
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StudentRegistrationDialog(
        institutionId: widget.institutionId,
        years: _years,
      ),
    );
    if (result == true) {
      await _refresh();
      if (mounted) _show('تم تسجيل الطالب بنجاح.');
    }
  }

  void _show(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'شؤون الطلاب',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: SeasColors.navy,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _loading ? 'جارٍ تحميل السجلات...' : 'عدد الطلاب: ${_students.length}',
                      style: const TextStyle(color: SeasColors.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _loading ? null : _addStudent,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('إضافة طالب'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'تعذر تحميل الطلاب',
        description: _error!,
        action: OutlinedButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('إعادة المحاولة'),
        ),
      );
    }
    if (_students.isEmpty) {
      return const _EmptyState(
        icon: Icons.school_outlined,
        title: 'لا يوجد طلاب بعد',
        description: 'أضف أول طالب إلى المؤسسة، ثم سجّله في السنة والصف المناسبين.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      itemCount: _students.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final student = _students[index];
        final name = student['full_name'] as String? ?? 'طالب دون اسم';
        final number = student['student_number'] as String? ?? '—';
        final status = student['status'] as String? ?? 'active';
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFE9F5F5),
              child: Text(
                name.isNotEmpty ? name.substring(0, 1) : 'ط',
                style: const TextStyle(color: SeasColors.navy, fontWeight: FontWeight.w800),
              ),
            ),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('الرقم الأكاديمي: $number'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Chip(label: Text(_statusText(status))),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'أولياء الأمور',
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (_) => GuardianLinksDialog(
                        institutionId: widget.institutionId,
                        student: student,
                      ),
                    );
                  },
                  icon: const Icon(Icons.family_restroom_outlined),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _statusText(String status) => switch (status) {
        'active' => 'نشط',
        'inactive' => 'غير نشط',
        'transferred' => 'منقول',
        'graduated' => 'متخرج',
        'withdrawn' => 'منسحب',
        _ => 'غير محدد',
      };
}

class _StudentRegistrationDialog extends StatefulWidget {
  const _StudentRegistrationDialog({
    required this.institutionId,
    required this.years,
  });

  final String institutionId;
  final List<Map<String, dynamic>> years;

  @override
  State<_StudentRegistrationDialog> createState() => _StudentRegistrationDialogState();
}

class _StudentRegistrationDialogState extends State<_StudentRegistrationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _name = TextEditingController();
  late final String _requestIdempotencyKey;
  String? _yearId;
  String? _unitId;
  List<Map<String, dynamic>> _units = [];
  bool _loadingUnits = false;
  bool _saving = false;
  String? _error;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _requestIdempotencyKey = _idempotencyKey();
    _yearId = widget.years.first['id'] as String;
    _loadUnits();
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadUnits() async {
    final yearId = _yearId;
    if (yearId == null) return;
    setState(() {
      _loadingUnits = true;
      _unitId = null;
      _units = [];
      _error = null;
    });
    try {
      final rows = await _client
          .from('academic_units')
          .select('id,name,unit_type')
          .eq('institution_id', widget.institutionId)
          .eq('academic_year_id', yearId)
          .inFilter('unit_type', ['class', 'section'])
          .eq('is_active', true)
          .order('name');
      if (!mounted) return;
      setState(() {
        _units = List<Map<String, dynamic>>.from(rows);
        _unitId = _units.isNotEmpty ? _units.first['id'] as String : null;
        _loadingUnits = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingUnits = false;
        _error = 'تعذر تحميل الصفوف التابعة للسنة الدراسية المحددة.';
      });
    }
  }

  String _idempotencyKey() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final suffix = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return 'student-register-${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_yearId == null || _unitId == null) {
      setState(() => _error = 'اختر السنة الدراسية والصف أولاً.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _client.rpc<Map<String, dynamic>>(
        'register_student',
        params: {
          'p_institution_id': widget.institutionId,
          'p_student_number': _number.text.trim(),
          'p_full_name': _name.text.trim(),
          'p_academic_year_id': _yearId,
          'p_academic_unit_id': _unitId,
          'p_idempotency_key': _requestIdempotencyKey,
          'p_date_of_birth': null,
          'p_user_id': null,
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } on PostgrestException {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر التسجيل. تحقق من تكرار الرقم الأكاديمي وصلاحيات الحساب والسنة الدراسية.';
        _saving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر الاتصال بالخدمة. لم نعرض التسجيل على أنه مكتمل؛ تحقق من السجل قبل إعادة المحاولة.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تسجيل طالب جديد'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _number,
                  decoration: const InputDecoration(labelText: 'الرقم الأكاديمي'),
                  validator: (v) => v == null || v.trim().isEmpty ? 'أدخل الرقم الأكاديمي' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'اسم الطالب'),
                  validator: (v) => v == null || v.trim().length < 2 ? 'أدخل اسم الطالب كاملاً' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _yearId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'السنة الدراسية'),
                  items: widget.years
                      .map((year) => DropdownMenuItem<String>(
                            value: year['id'] as String,
                            child: Text(year['name'] as String),
                          ))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (value) {
                          setState(() => _yearId = value);
                          _loadUnits();
                        },
                ),
                const SizedBox(height: 12),
                if (_loadingUnits)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _unitId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'الصف / الشعبة'),
                    items: _units
                        .map((unit) => DropdownMenuItem<String>(
                              value: unit['id'] as String,
                              child: Text(unit['name'] as String),
                            ))
                        .toList(),
                    onChanged: _saving || _units.isEmpty
                        ? null
                        : (value) => setState(() => _unitId = value),
                  ),
                if (_units.isEmpty && !_loadingUnits)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'لا توجد صفوف نشطة لهذه السنة. أنشئ الهيكل الأكاديمي أولاً.',
                      style: TextStyle(color: SeasColors.muted),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _saving || _loadingUnits || _units.isEmpty ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('حفظ وتسجيل'),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: SeasColors.teal),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(description, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
