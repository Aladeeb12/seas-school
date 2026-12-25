import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/attendance_permissions.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _units = [];
  List<Map<String, dynamic>> _students = [];
  final Map<String, String?> _statuses = {};
  String? _yearId;
  String? _unitId;
  DateTime _date = DateTime.now();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  bool get _canRecord => AttendancePermissions.canRecord(widget.roles);
  bool get _isTeacherOnly =>
      widget.roles.contains('teacher') &&
      !AttendancePermissions.canManageAllUnits(widget.roles);

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final years = List<Map<String, dynamic>>.from(
        await _db
            .from('academic_years')
            .select('id,name,status')
            .eq('institution_id', widget.institutionId)
            .inFilter('status', ['planned', 'active'])
            .order('starts_on', ascending: false),
      );
      final selectedYear = years.any((year) => year['id'] == _yearId)
          ? _yearId
          : (years.isEmpty ? null : years.first['id'] as String);
      final units = await _loadUnits(selectedYear);
      final selectedUnit = units.any((unit) => unit['id'] == _unitId)
          ? _unitId
          : (units.isEmpty ? null : units.first['id'] as String);
      final students = await _loadStudents(selectedYear, selectedUnit);
      if (!mounted) { return; }
      setState(() {
        _years = years;
        _yearId = selectedYear;
        _units = units;
        _unitId = selectedUnit;
        _students = students;
        _loading = false;
      });
      final statuses = await _loadStatuses(selectedUnit);
      if (!mounted) { return; }
      setState(() {
        _statuses
          ..clear()
          ..addAll(statuses);
        _notice = null;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل سجل الحضور. تحقق من الاتصال وصلاحيات الصف.';
      });
    }
  }

  Future<List<Map<String, dynamic>>> _loadUnits(String? yearId) async {
    if (yearId == null) { return <Map<String, dynamic>>[]; }
    final units = List<Map<String, dynamic>>.from(
      await _db
          .from('academic_units')
          .select('id,name,unit_type')
          .eq('institution_id', widget.institutionId)
          .eq('academic_year_id', yearId)
          .eq('is_active', true)
          .order('name'),
    );
    if (!_isTeacherOnly) { return units; }

    final userId = _db.auth.currentUser?.id;
    if (userId == null) { return <Map<String, dynamic>>[]; }
    final teacher = await _db
        .from('teacher_profiles')
        .select('id')
        .eq('institution_id', widget.institutionId)
        .eq('user_id', userId)
        .eq('status', 'active')
        .maybeSingle();
    if (teacher == null) { return <Map<String, dynamic>>[]; }

    final assignments = List<Map<String, dynamic>>.from(
      await _db
          .from('teacher_assignments')
          .select('academic_unit_id')
          .eq('institution_id', widget.institutionId)
          .eq('teacher_id', teacher['id'])
          .eq('academic_year_id', yearId)
          .eq('is_active', true),
    );
    final assignedIds =
        assignments.map((row) => row['academic_unit_id'] as String).toSet();
    return units.where((unit) => assignedIds.contains(unit['id'])).toList();
  }

  Future<List<Map<String, dynamic>>> _loadStudents(
    String? yearId,
    String? unitId,
  ) async {
    if (yearId == null || unitId == null) {
      return <Map<String, dynamic>>[];
    }
    final enrollments = List<Map<String, dynamic>>.from(
      await _db
          .from('student_enrollments')
          .select('student_id,roll_number')
          .eq('institution_id', widget.institutionId)
          .eq('academic_year_id', yearId)
          .eq('academic_unit_id', unitId)
          .eq('status', 'enrolled')
          .order('roll_number'),
    );
    final studentIds =
        enrollments.map((row) => row['student_id'] as String).toList();
    if (studentIds.isEmpty) { return <Map<String, dynamic>>[]; }

    final profiles = List<Map<String, dynamic>>.from(
      await _db
          .from('student_profiles')
          .select('id,student_number,full_name')
          .eq('institution_id', widget.institutionId)
          .inFilter('id', studentIds),
    );
    final profileIndex = {
      for (final profile in profiles) profile['id'] as String: profile,
    };
    return enrollments
        .where((row) => profileIndex.containsKey(row['student_id']))
        .map((row) => {
              ...profileIndex[row['student_id']]!,
              'roll_number': row['roll_number'],
            })
        .toList();
  }

  Future<Map<String, String?>> _loadStatuses(String? unitId) async {
    if (unitId == null || _students.isEmpty) {
      return <String, String?>{};
    }
    final rows = List<Map<String, dynamic>>.from(
      await _db
          .from('attendance_records')
          .select('student_id,status')
          .eq('institution_id', widget.institutionId)
          .eq('academic_unit_id', unitId)
          .eq('attendance_date', _dateValue(_date)),
    );
    return {
      for (final row in rows)
        row['student_id'] as String: row['status'] as String,
    };
  }

  Future<void> _selectYear(String? value) async {
    if (value == null) { return; }
    setState(() {
      _yearId = value;
      _unitId = null;
      _students = [];
      _statuses.clear();
      _loading = true;
      _error = null;
    });
    try {
      final units = await _loadUnits(value);
      final unitId = units.isEmpty ? null : units.first['id'] as String;
      final students = await _loadStudents(value, unitId);
      if (!mounted) { return; }
      setState(() {
        _units = units;
        _unitId = unitId;
        _students = students;
        _loading = false;
      });
      final statuses = await _loadStatuses(unitId);
      if (!mounted) { return; }
      setState(() {
        _statuses
          ..clear()
          ..addAll(statuses);
        _notice = null;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل صفوف السنة الدراسية المحددة.';
      });
    }
  }

  Future<void> _selectUnit(String? value) async {
    if (value == null || _yearId == null) { return; }
    setState(() {
      _unitId = value;
      _students = [];
      _statuses.clear();
      _loading = true;
      _error = null;
    });
    try {
      final students = await _loadStudents(_yearId, value);
      if (!mounted) { return; }
      setState(() {
        _students = students;
        _loading = false;
      });
      final statuses = await _loadStatuses(value);
      if (!mounted) { return; }
      setState(() {
        _statuses
          ..clear()
          ..addAll(statuses);
        _notice = null;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل طلاب الصف المحدد.';
      });
    }
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null) { return; }
    setState(() {
      _date = selected;
      _loading = true;
      _error = null;
    });
    try {
      final statuses = await _loadStatuses(_unitId);
      if (!mounted) { return; }
      setState(() {
        _statuses
          ..clear()
          ..addAll(statuses);
        _loading = false;
        _notice = null;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل سجل اليوم المحدد.';
      });
    }
  }

  Future<void> _save() async {
    if (!_canRecord || _unitId == null || _students.isEmpty) { return; }
    final selected = _students
        .where((student) => _statuses[student['id'] as String] != null)
        .toList();
    if (selected.isEmpty) {
      _message('حدد حالة طالب واحد على الأقل قبل الحفظ.');
      return;
    }
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول من جديد.');
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final rows = selected.map((student) => {
            'institution_id': widget.institutionId,
            'student_id': student['id'],
            'academic_unit_id': _unitId,
            'attendance_date': _dateValue(_date),
            'status': _statuses[student['id'] as String],
            'recorded_by': userId,
          }).toList();
      await _db.from('attendance_records').upsert(
            rows,
            onConflict: 'institution_id,student_id,attendance_date',
          );
      final updatedStatuses = await _loadStatuses(_unitId);
      if (!mounted) { return; }
      setState(() {
        _statuses
          ..clear()
          ..addAll(updatedStatuses);
        _saving = false;
        _notice = 'تم حفظ حضور ${selected.length} طالباً.';
      });
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = error.code == '42501'
            ? 'لا تملك صلاحية تسجيل الحضور لهذا الصف.'
            : 'رفضت قاعدة البيانات حفظ سجل الحضور. تحقق من التكليفات والبيانات.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = 'تعذر تأكيد الحفظ. أعد تحميل السجل قبل إعادة المحاولة.';
      });
    }
  }

  String _dateValue(DateTime value) => value.toIso8601String().substring(0, 10);

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final marked = _statuses.values.where((value) => value != null).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الحضور والغياب',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('تسجيل حضور الطلاب حسب الصف والتكليف الأكاديمي.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _saving ? null : _loadInitial,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _loadInitial,
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 220,
                              child: DropdownButtonFormField<String>(
                                initialValue: _yearId,
                                decoration: const InputDecoration(
                                  labelText: 'السنة الدراسية',
                                ),
                                items: _years
                                    .map(
                                      (year) => DropdownMenuItem<String>(
                                        value: year['id'] as String,
                                        child: Text(year['name'] as String),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _saving ? null : _selectYear,
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: DropdownButtonFormField<String>(
                                initialValue: _unitId,
                                decoration: const InputDecoration(
                                  labelText: 'الصف أو الشعبة المكلف بها',
                                ),
                                items: _units
                                    .map(
                                      (unit) => DropdownMenuItem<String>(
                                        value: unit['id'] as String,
                                        child: Text(
                                          unit['name'] as String,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _saving || _units.isEmpty
                                    ? null
                                    : _selectUnit,
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: _saving ? null : _selectDate,
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: Text(_dateValue(_date)),
                            ),
                          ],
                        ),
                        if (_isTeacherOnly)
                          const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: Text(
                              'تظهر لك الصفوف التي لديك تكليف فعّال بها فقط.',
                              style: TextStyle(color: SeasColors.muted),
                            ),
                          ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'الطلاب: ${_students.length} • تم تحديد الحالة: $marked',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: _saving ||
                                      !_canRecord ||
                                      _students.isEmpty ||
                                      marked == 0
                                  ? null
                                  : _save,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.save_outlined),
                              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الحضور'),
                            ),
                          ],
                        ),
                        if (_notice != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _notice!,
                              style: const TextStyle(color: SeasColors.teal),
                            ),
                          ),
                        const SizedBox(height: 12),
                        if (_units.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'لا توجد صفوف متاحة. تحقق من السنة الدراسية أو تكليفات المعلم.',
                            ),
                          )
                        else if (_students.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا يوجد طلاب مسجلون في الصف المحدد.'),
                          )
                        else
                          ..._students.map(_buildStudentRow),
                        const SizedBox(height: 16),
                        const Text(
                          'الحالات غير المحددة لا تُحفظ كسجلات غياب تلقائياً؛ اختر حالة كل طالب تريد تسجيله.',
                          style: TextStyle(color: SeasColors.muted),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildStudentRow(Map<String, dynamic> student) {
    final id = student['id'] as String;
    final status = _statuses[id];
    final studentName = student['full_name'] as String;
    final number = student['student_number']?.toString() ?? '—';
    final rollNumber = student['roll_number']?.toString();
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFE9F5F5),
          child: Text(
            studentName.isEmpty ? 'ط' : studentName.substring(0, 1),
            style: const TextStyle(
              color: SeasColors.navy,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(studentName),
        subtitle: Text(
          'الرقم الأكاديمي: ' + number +
              (rollNumber == null ? '' : ' • رقم الجلوس: ' + rollNumber),
        ),
        trailing: SizedBox(
          width: 132,
          child: DropdownButtonFormField<String>(
            initialValue: status,
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            ),
            hint: const Text('الحالة'),
            items: const [
              DropdownMenuItem(value: 'present', child: Text('حاضر')),
              DropdownMenuItem(value: 'absent', child: Text('غائب')),
              DropdownMenuItem(value: 'late', child: Text('متأخر')),
              DropdownMenuItem(value: 'excused', child: Text('مستأذن')),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() {
                      _statuses[id] = value;
                      _notice = null;
                    }),
          ),
        ),
      ),
    );
  }
}
