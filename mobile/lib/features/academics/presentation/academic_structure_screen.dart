import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/seas_theme.dart';

class AcademicStructureScreen extends StatefulWidget {
  const AcademicStructureScreen({required this.institutionId, required this.roles, super.key});
  final String institutionId;
  final Set<String> roles;
  @override
  State<AcademicStructureScreen> createState() => _AcademicStructureScreenState();
}

class _AcademicStructureScreenState extends State<AcademicStructureScreen> {
  SupabaseClient get db => Supabase.instance.client;
  List<Map<String, dynamic>> years = [];
  List<Map<String, dynamic>> units = [];
  String? yearId;
  bool loading = true;
  bool saving = false;
  String? error;
  bool get canManage => widget.roles.any((r) => {'institution_admin','school_admin','registrar'}.contains(r));

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final rows = await db.from('academic_years').select('id,name,status')
          .eq('institution_id', widget.institutionId).order('name', ascending: false);
      final nextYears = List<Map<String, dynamic>>.from(rows);
      final selected = nextYears.any((r) => r['id'] == yearId)
          ? yearId : (nextYears.isEmpty ? null : nextYears.first['id'] as String);
      final nextUnits = selected == null ? <Map<String, dynamic>>[] :
          List<Map<String, dynamic>>.from(await db.from('academic_units')
            .select('id,name,unit_type,is_active').eq('institution_id', widget.institutionId)
            .eq('academic_year_id', selected).order('name'));
      if (!mounted) return;
      setState(() { years = nextYears; yearId = selected; units = nextUnits; loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل الهيكل الأكاديمي. تحقق من الاتصال والصلاحيات.'; });
    }
  }

  Future<String?> ask(String title, String label) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(labelText: label)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('حفظ')),
      ],
    ));
    controller.dispose();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> addYear() async {
    final name = await ask('إنشاء سنة دراسية', 'مثال: 2026-2027');
    if (name == null) return;
    final now = DateTime.now();
    setState(() => saving = true);
    try {
      final row = await db.from('academic_years').insert({
        'institution_id': widget.institutionId, 'name': name,
        'starts_on': DateTime(now.year, 8, 1).toIso8601String().substring(0, 10),
        'ends_on': DateTime(now.year + 1, 6, 30).toIso8601String().substring(0, 10),
        'status': 'planned',
      }).select('id').single();
      yearId = row['id'] as String;
      await load();
      if (mounted) message('تم إنشاء السنة الدراسية.');
    } on PostgrestException catch (e) {
      if (mounted) message(e.code == '23505' ? 'اسم السنة الدراسية مكرر.' : 'رفضت قاعدة البيانات العملية.');
    } catch (_) { if (mounted) message('تعذر إنشاء السنة الدراسية.'); }
    finally { if (mounted) setState(() => saving = false); }
  }

  Future<void> addUnit() async {
    final selected = yearId;
    if (selected == null) return;
    final name = await ask('إضافة صف دراسي', 'اسم الصف');
    if (name == null) return;
    setState(() => saving = true);
    try {
      await db.from('academic_units').insert({
        'institution_id': widget.institutionId, 'academic_year_id': selected,
        'unit_type': 'grade', 'name': name, 'is_active': true,
      });
      await load();
      if (mounted) message('تمت إضافة الصف.');
    } on PostgrestException catch (e) {
      if (mounted) message(e.code == '23505' ? 'يوجد سجل مكرر.' : e.code == '42501' ? 'ليس لديك صلاحية.' : 'رفضت قاعدة البيانات العملية.');
    } catch (_) { if (mounted) message('تعذر إضافة الصف.'); }
    finally { if (mounted) setState(() => saving = false); }
  }

  void message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('الهيكل الأكاديمي', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: SeasColors.navy)),
          Text('إدارة السنوات الدراسية والصفوف والمراحل.'),
        ])),
        IconButton(onPressed: loading || saving ? null : load, icon: const Icon(Icons.refresh)),
        if (canManage) OutlinedButton(onPressed: saving ? null : addYear, child: const Text('سنة جديدة')),
        const SizedBox(width: 8),
        if (canManage) ElevatedButton(onPressed: saving || yearId == null ? null : addUnit, child: const Text('إضافة صف')),
      ]),
    ),
    const Divider(height: 1),
    Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
      error != null ? Center(child: Text(error!)) :
      years.isEmpty ? Center(child: Text(canManage ? 'أنشئ السنة الدراسية الأولى للبدء.' : 'لا توجد سنوات دراسية.')) :
      ListView(padding: const EdgeInsets.all(24), children: [
        DropdownButtonFormField<String>(
          initialValue: yearId,
          decoration: const InputDecoration(labelText: 'السنة الدراسية'),
          items: years.map((y) => DropdownMenuItem<String>(
            value: y['id'] as String, child: Text((y['name'] as String) + ' • ' + (y['status'] as String)),
          )).toList(),
          onChanged: (v) async { setState(() { yearId = v; loading = true; }); await load(); },
        ),
        const SizedBox(height: 16),
        Text('الصفوف والمراحل: ' + units.length.toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        if (units.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد صفوف في هذه السنة.')),
        ...units.map((u) => Card(child: ListTile(
          leading: const Icon(Icons.account_tree_outlined, color: SeasColors.teal),
          title: Text(u['name'] as String),
          subtitle: Text(u['unit_type'] as String),
          trailing: Chip(label: Text(u['is_active'] == true ? 'نشط' : 'متوقف')),
        ))),
      ]),
    ),
  ]);
}
