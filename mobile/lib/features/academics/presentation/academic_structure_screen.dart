import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/academic_permissions.dart';

class AcademicStructureScreen extends StatefulWidget {
  const AcademicStructureScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<AcademicStructureScreen> createState() => _AcademicStructureScreenState();
}

class _AcademicStructureScreenState extends State<AcademicStructureScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _units = [];
  String? _yearId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _canManageYears => AcademicPermissions.canManageYears(widget.roles);
  bool get _canManageUnits => AcademicPermissions.canManageUnits(widget.roles);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _db
          .from('academic_years')
          .select('id,name,status,starts_on,ends_on')
          .eq('institution_id', widget.institutionId)
          .order('starts_on', ascending: false);
      final nextYears = List<Map<String, dynamic>>.from(rows);
      final selectedId = nextYears.any((row) => row['id'] == _yearId)
          ? _yearId
          : (nextYears.isEmpty ? null : nextYears.first['id'] as String);
      final nextUnits = await _fetchUnits(selectedId);

      if (!mounted) { return; }
      setState(() {
        _years = nextYears;
        _yearId = selectedId;
        _units = nextUnits;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الهيكل الأكاديمي. تحقق من الاتصال والصلاحيات.';
      });
    }
  }

  Future<List<Map<String, dynamic>>> _fetchUnits(String? selectedYearId) async {
    if (selectedYearId == null) { return <Map<String, dynamic>>[]; }

    final rows = await _db
        .from('academic_units')
        .select('id,name,unit_type,is_active,code')
        .eq('institution_id', widget.institutionId)
        .eq('academic_year_id', selectedYearId)
        .order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _selectYear(String? value) async {
    if (value == null) { return; }
    setState(() {
      _yearId = value;
      _loading = true;
      _error = null;
    });

    try {
      final nextUnits = await _fetchUnits(value);
      if (!mounted) { return; }
      setState(() {
        _units = nextUnits;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الصفوف التابعة للسنة المحددة.';
      });
    }
  }

  Future<void> _addYear() async {
    final draft = await _askForYear();
    if (draft == null) { return; }

    setState(() => _saving = true);
    try {
      final row = await _db
          .from('academic_years')
          .insert({
            'institution_id': widget.institutionId,
            'name': draft.name,
            'starts_on': _dateValue(draft.startsOn),
            'ends_on': _dateValue(draft.endsOn),
            'status': 'planned',
          })
          .select('id')
          .single();

      _yearId = row['id'] as String;
      await _load();
      if (mounted) { _showMessage('تم إنشاء السنة الدراسية.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _showMessage(
          error.code == '23505'
              ? 'اسم السنة الدراسية مكرر.'
              : error.code == '42501'
                  ? 'ليس لديك صلاحية إنشاء سنة دراسية.'
                  : 'رفضت قاعدة البيانات إنشاء السنة الدراسية.',
        );
      }
    } catch (_) {
      if (mounted) { _showMessage('تعذر إنشاء السنة الدراسية.'); }
    } finally {
      if (mounted) { setState(() => _saving = false); }
    }
  }

  Future<_AcademicYearDraft?> _askForYear() async {
    final nameController = TextEditingController();
    final now = DateTime.now();
    final startYear = now.month >= 7 ? now.year : now.year - 1;
    var startsOn = DateTime(startYear, 8, 1);
    var endsOn = DateTime(startYear + 1, 6, 30);
    var validationMessage = '';

    final result = await showDialog<_AcademicYearDraft>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إنشاء سنة دراسية'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'اسم السنة الدراسية',
                    hintText: 'مثال: 2026-2027',
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تاريخ البداية'),
                  subtitle: Text(_dateValue(startsOn)),
                  trailing: const Icon(Icons.calendar_month_outlined),
                  onTap: () async {
                    final selected = await showDatePicker(
                      context: dialogContext,
                      initialDate: startsOn,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setDialogState(() => startsOn = selected);
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تاريخ النهاية'),
                  subtitle: Text(_dateValue(endsOn)),
                  trailing: const Icon(Icons.event_outlined),
                  onTap: () async {
                    final selected = await showDatePicker(
                      context: dialogContext,
                      initialDate: endsOn,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setDialogState(() => endsOn = selected);
                    }
                  },
                ),
                if (validationMessage.isNotEmpty)
                  Text(
                    validationMessage,
                    style: const TextStyle(color: Colors.red),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  setDialogState(() => validationMessage = 'أدخل اسم السنة الدراسية.');
                  return;
                }
                if (!endsOn.isAfter(startsOn)) {
                  setDialogState(
                    () => validationMessage = 'يجب أن يكون تاريخ النهاية بعد البداية.',
                  );
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  _AcademicYearDraft(
                    name: name,
                    startsOn: startsOn,
                    endsOn: endsOn,
                  ),
                );
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    return result;
  }

  Future<void> _addUnit() async {
    final selectedYearId = _yearId;
    if (selectedYearId == null) { return; }

    final draft = await _askForUnit();
    if (draft == null) { return; }

    setState(() => _saving = true);
    try {
      await _db.from('academic_units').insert({
        'institution_id': widget.institutionId,
        'academic_year_id': selectedYearId,
        'unit_type': draft.type,
        'name': draft.name,
        'is_active': true,
      });

      await _selectYear(selectedYearId);
      if (mounted) { _showMessage('تمت إضافة العنصر الأكاديمي.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _showMessage(
          error.code == '23505'
              ? 'يوجد عنصر أكاديمي بالاسم نفسه.'
              : error.code == '42501'
                  ? 'ليس لديك صلاحية إدارة الهيكل الأكاديمي.'
                  : 'رفضت قاعدة البيانات العملية.',
        );
      }
    } catch (_) {
      if (mounted) { _showMessage('تعذر إضافة العنصر الأكاديمي.'); }
    } finally {
      if (mounted) { setState(() => _saving = false); }
    }
  }

  Future<_AcademicUnitDraft?> _askForUnit() async {
    final nameController = TextEditingController();
    var unitType = 'grade';
    var validationMessage = '';

    final result = await showDialog<_AcademicUnitDraft>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة عنصر أكاديمي'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'الاسم'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: unitType,
                  decoration: const InputDecoration(labelText: 'نوع العنصر'),
                  items: const [
                    DropdownMenuItem(value: 'stage', child: Text('مرحلة')),
                    DropdownMenuItem(value: 'grade', child: Text('صف دراسي')),
                    DropdownMenuItem(value: 'class', child: Text('فصل')),
                    DropdownMenuItem(value: 'section', child: Text('شعبة')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => unitType = value);
                    }
                  },
                ),
                if (validationMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      validationMessage,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  setDialogState(() => validationMessage = 'أدخل اسم العنصر الأكاديمي.');
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  _AcademicUnitDraft(name: name, type: unitType),
                );
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    return result;
  }

  void _showMessage(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
  }

  String _dateValue(DateTime value) => value.toIso8601String().substring(0, 10);

  String _unitTypeLabel(String value) => switch (value) {
        'stage' => 'مرحلة',
        'grade' => 'صف دراسي',
        'class' => 'فصل',
        'section' => 'شعبة',
        _ => 'عنصر أكاديمي',
      };

  @override
  Widget build(BuildContext context) {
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
                      'الهيكل الأكاديمي',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('إدارة السنوات الدراسية والمراحل والصفوف والفصول والشعب.'),
                  ],
                ),
              ),
              IconButton(
                onPressed: _loading || _saving ? null : _load,
                icon: const Icon(Icons.refresh),
                tooltip: 'تحديث',
              ),
              if (_canManageYears)
                OutlinedButton(
                  onPressed: _saving ? null : _addYear,
                  child: const Text('سنة جديدة'),
                ),
              const SizedBox(width: 8),
              if (_canManageUnits)
                ElevatedButton(
                  onPressed: _saving || _yearId == null ? null : _addUnit,
                  child: const Text('إضافة عنصر'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : _years.isEmpty
                      ? Center(
                          child: Text(
                            _canManageYears
                                ? 'أنشئ السنة الدراسية الأولى للبدء.'
                                : 'لا توجد سنوات دراسية.',
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            DropdownButtonFormField<String>(
                              initialValue: _yearId,
                              decoration: const InputDecoration(
                                labelText: 'السنة الدراسية',
                              ),
                              items: _years
                                  .map(
                                    (year) => DropdownMenuItem<String>(
                                      value: year['id'] as String,
                                      child: Text(
                                        '${year['name']} • ${year['status']}',
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _selectYear,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'العناصر الأكاديمية: ${_units.length}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                            if (_units.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('لا توجد عناصر أكاديمية في هذه السنة.'),
                              ),
                            ..._units.map(
                              (unit) => Card(
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.account_tree_outlined,
                                    color: SeasColors.teal,
                                  ),
                                  title: Text(unit['name'] as String),
                                  subtitle: Text(
                                    _unitTypeLabel(unit['unit_type'] as String),
                                  ),
                                  trailing: Chip(
                                    label: Text(
                                      unit['is_active'] == true ? 'نشط' : 'متوقف',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
        ),
      ],
    );
  }
}

class _AcademicYearDraft {
  const _AcademicYearDraft({
    required this.name,
    required this.startsOn,
    required this.endsOn,
  });

  final String name;
  final DateTime startsOn;
  final DateTime endsOn;
}

class _AcademicUnitDraft {
  const _AcademicUnitDraft({required this.name, required this.type});

  final String name;
  final String type;
}
