import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/fee_permissions.dart';

class FeesScreen extends StatefulWidget {
  const FeesScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  final _defaultAmount = TextEditingController();
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _accounts = [];
  Map<String, List<Map<String, dynamic>>> _paymentsByAccount = {};
  String? _yearId;
  String _currency = 'YER';
  bool _feesEnabled = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _canManagePolicy => FeePermissions.canManagePolicy(widget.roles);
  bool get _canOperateLedger => FeePermissions.canOperateLedger(widget.roles);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _defaultAmount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final policy = await _db
          .from('fee_policies')
          .select('fees_enabled,default_amount,currency')
          .eq('institution_id', widget.institutionId)
          .maybeSingle();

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

      final rawAccounts = selectedYear == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('student_fee_accounts')
                  .select(
                    'id,student_id,assessed_amount,discount_amount,waived_amount,status,due_date',
                  )
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', selectedYear)
                  .order('created_at', ascending: false),
            );

      final studentIds = rawAccounts
          .map((account) => account['student_id'] as String)
          .toSet()
          .toList();
      final accountIds =
          rawAccounts.map((account) => account['id'] as String).toList();

      final students = studentIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('student_profiles')
                  .select('id,student_number,full_name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', studentIds),
            );

      final payments = accountIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('fee_payments')
                  .select('id,fee_account_id,amount,reversal_of,payment_method,received_at,note')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('fee_account_id', accountIds),
            );

      final studentIndex = {
        for (final student in students) student['id'] as String: student,
      };
      final paidIndex = <String, double>{};
      final paymentsByAccount = <String, List<Map<String, dynamic>>>{};
      for (final payment in payments) {
        final accountId = payment['fee_account_id'] as String;
        final value = (payment['amount'] as num).toDouble();
        final sign = payment['reversal_of'] == null ? 1 : -1;
        paidIndex.update(
          accountId,
          (previous) => previous + value * sign,
          ifAbsent: () => value * sign,
        );
        paymentsByAccount.putIfAbsent(accountId, () => []).add(payment);
      }

      final accounts = rawAccounts.map((account) {
        final student = studentIndex[account['student_id']];
        return {
          ...account,
          'student_name': student?['full_name'] ?? 'طالب غير معروف',
          'student_number': student?['student_number'] ?? '—',
          'paid_amount': paidIndex[account['id']] ?? 0.0,
        };
      }).toList();

      if (!mounted) { return; }
      setState(() {
        _years = years;
        _yearId = selectedYear;
        _accounts = accounts;
        _paymentsByAccount = paymentsByAccount;
        _feesEnabled = policy?['fees_enabled'] == true;
        _currency = policy?['currency'] as String? ?? 'YER';
        _defaultAmount.text =
            (policy?['default_amount'] as num? ?? 0).toStringAsFixed(2);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل بيانات الرسوم. تحقق من الاتصال والصلاحيات.';
      });
    }
  }

  Future<void> _savePolicy() async {
    if (!_canManagePolicy) { return; }
    final amount = double.tryParse(_defaultAmount.text.trim());
    if (amount == null || !amount.isFinite || amount < 0) {
      _message('أدخل مبلغاً افتراضياً صحيحاً لا يقل عن صفر.');
      return;
    }

    setState(() => _saving = true);
    try {
      await _db.from('fee_policies').upsert({
        'institution_id': widget.institutionId,
        'fees_enabled': _feesEnabled,
        'default_amount': amount,
        'currency': _currency,
        'updated_by': _db.auth.currentUser?.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'institution_id');

      await _load();
      if (mounted) { _message('تم حفظ سياسة الرسوم.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'ليس لديك صلاحية تعديل سياسة الرسوم.'
              : 'رفضت قاعدة البيانات حفظ سياسة الرسوم.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر حفظ سياسة الرسوم.'); }
    } finally {
      if (mounted) { setState(() => _saving = false); }
    }
  }

  Future<void> _applyDefaultFees() async {
    final yearId = _yearId;
    if (yearId == null || !_feesEnabled || !_canOperateLedger) { return; }

    setState(() => _saving = true);
    try {
      final result = await _db.rpc<int>(
        'apply_default_fees_to_enrolled_students',
        params: {
          'p_institution_id': widget.institutionId,
          'p_academic_year_id': yearId,
        },
      );
      await _load();
      if (mounted) {
        _message('تم إنشاء حسابات رسوم جديدة لعدد ' + result.toString() + ' طالب.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('FEES_DISABLED')
              ? 'فعّل الرسوم أولاً.'
              : 'تعذر تطبيق الرسوم؛ تحقق من الصلاحيات والسنة المختارة.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر تطبيق الرسوم على الطلاب.'); }
    } finally {
      if (mounted) { setState(() => _saving = false); }
    }
  }

  Future<void> _collectPayment(Map<String, dynamic> account) async {
    final balance = _balance(account);
    if (balance <= 0 || !_canOperateLedger) { return; }

    final amountController =
        TextEditingController(text: balance.toStringAsFixed(2));
    final noteController = TextEditingController();
    final idempotencyKey = _newIdempotencyKey();
    var paymentMethod = 'cash';
    var busy = false;
    var errorMessage = '';

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('تحصيل دفعة: ' + account['student_name'].toString()),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('المتبقي: ' + _money(balance)),
                const SizedBox(height: 12),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'مبلغ الدفعة'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: paymentMethod,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('نقداً')),
                    DropdownMenuItem(value: 'bank', child: Text('بنك')),
                    DropdownMenuItem(value: 'transfer', child: Text('حوالة')),
                    DropdownMenuItem(value: 'other', child: Text('أخرى')),
                  ],
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setDialogState(() => paymentMethod = value);
                          }
                        },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
                ),
                if (errorMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      errorMessage,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final amount =
                          double.tryParse(amountController.text.trim());
                      if (amount == null ||
                          !amount.isFinite ||
                          amount <= 0 ||
                          amount > balance) {
                        setDialogState(
                          () => errorMessage =
                              'أدخل مبلغاً موجباً لا يتجاوز الرصيد المتبقي.',
                        );
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        errorMessage = '';
                      });
                      try {
                        await _db.rpc<Map<String, dynamic>>(
                          'record_fee_payment',
                          params: {
                            'p_institution_id': widget.institutionId,
                            'p_fee_account_id': account['id'],
                            'p_amount': amount,
                            'p_payment_method': paymentMethod,
                            'p_idempotency_key': idempotencyKey,
                            'p_note': noteController.text.trim().isEmpty
                                ? null
                                : noteController.text.trim(),
                          },
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } on PostgrestException catch (error) {
                        setDialogState(() {
                          busy = false;
                          errorMessage = error.message.contains(
                            'PAYMENT_EXCEEDS_BALANCE',
                          )
                              ? 'تغير الرصيد بسبب عملية أخرى؛ حدّث البيانات.'
                              : 'تعذر تسجيل الدفعة. أعد المحاولة بنفس البيانات.';
                        });
                      } catch (_) {
                        setDialogState(() {
                          busy = false;
                          errorMessage =
                              'تعذر تأكيد العملية. أعد المحاولة بنفس البيانات.';
                        });
                      }
                    },
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('تسجيل الدفعة'),
            ),
          ],
        ),
      ),
    );

    amountController.dispose();
    noteController.dispose();
    if (saved == true) {
      await _load();
      if (mounted) { _message('تم تسجيل الدفعة في السجل المالي.'); }
    }
  }

  Future<void> _editAssessment(Map<String, dynamic> account) async {
    if (!_canOperateLedger) { return; }
    final assessed = TextEditingController(
      text: (account['assessed_amount'] as num).toStringAsFixed(2),
    );
    final discount = TextEditingController(
      text: (account['discount_amount'] as num).toStringAsFixed(2),
    );
    final waived = TextEditingController(
      text: (account['waived_amount'] as num).toStringAsFixed(2),
    );
    var saving = false;
    var errorMessage = '';

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('تعديل رسوم: ' + account['student_name'].toString()),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: assessed,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الرسوم المستحقة'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: discount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الخصم'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: waived,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الإعفاء'),
                ),
                if (errorMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      errorMessage,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final nextAssessed = double.tryParse(assessed.text.trim());
                      final nextDiscount = double.tryParse(discount.text.trim());
                      final nextWaived = double.tryParse(waived.text.trim());
                      if (nextAssessed == null ||
                          nextDiscount == null ||
                          nextWaived == null ||
                          !nextAssessed.isFinite ||
                          !nextDiscount.isFinite ||
                          !nextWaived.isFinite ||
                          nextAssessed < 0 ||
                          nextDiscount < 0 ||
                          nextWaived < 0 ||
                          nextDiscount + nextWaived > nextAssessed) {
                        setDialogState(
                          () => errorMessage =
                              'تحقق من المبالغ؛ الخصم والإعفاء لا يتجاوزان الرسوم.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        errorMessage = '';
                      });
                      try {
                        await _db
                            .from('student_fee_accounts')
                            .update({
                              'assessed_amount': nextAssessed,
                              'discount_amount': nextDiscount,
                              'waived_amount': nextWaived,
                            })
                            .eq('institution_id', widget.institutionId)
                            .eq('id', account['id'] as String);
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } on PostgrestException catch (error) {
                        setDialogState(() {
                          saving = false;
                          errorMessage = error.message.contains(
                            'FEE_ASSESSMENT_BELOW_PAID',
                          )
                              ? 'لا يمكن خفض المستحق إلى أقل من صافي المبلغ المحصل.'
                              : 'تعذر حفظ التعديل؛ تحقق من الصلاحيات والبيانات.';
                        });
                      } catch (_) {
                        setDialogState(() {
                          saving = false;
                          errorMessage = 'تعذر حفظ التعديل.';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );

    assessed.dispose();
    discount.dispose();
    waived.dispose();
    if (saved == true) {
      await _load();
      if (mounted) { _message('تم تحديث استحقاق الطالب.'); }
    }
  }

  Future<void> _reversePayment(Map<String, dynamic> payment) async {
    if (!_canOperateLedger || payment['reversal_of'] != null) { return; }
    final paymentId = payment['id'] as String;
    final hasReversal = _paymentsByAccount.values
        .expand((rows) => rows)
        .any((row) => row['reversal_of'] == paymentId);
    if (hasReversal) {
      _message('هذه الدفعة معكوسة مسبقاً.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('عكس الدفعة'),
        content: Text(
          'سيُضاف قيد عكسي مستقل بمبلغ ' +
              _money((payment['amount'] as num).toDouble()) +
              ' ولن تُحذف الدفعة الأصلية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد العكس'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }

    try {
      await _db.rpc<Map<String, dynamic>>(
        'reverse_fee_payment',
        params: {
          'p_institution_id': widget.institutionId,
          'p_original_payment_id': paymentId,
          'p_idempotency_key': _newIdempotencyKey(),
          'p_note': 'عكس بطلب مسؤول المالية',
        },
      );
      await _load();
      if (mounted) { _message('تم تسجيل القيد العكسي.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('PAYMENT_ALREADY_REVERSED')
              ? 'هذه الدفعة معكوسة مسبقاً.'
              : 'تعذر عكس الدفعة؛ حدّث السجل وتحقق من حالتها.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر عكس الدفعة.'); }
    }
  }

  Future<void> _selectYear(String? value) async {
    if (value == null) { return; }
    setState(() {
      _yearId = value;
      _loading = true;
    });
    await _load();
  }

  double _balance(Map<String, dynamic> account) {
    final total = (account['assessed_amount'] as num).toDouble();
    final discount = (account['discount_amount'] as num).toDouble();
    final waived = (account['waived_amount'] as num).toDouble();
    final paid = (account['paid_amount'] as num).toDouble();
    return max(0, total - discount - waived - paid);
  }

  String _money(double amount) => amount.toStringAsFixed(2) + ' ' + _currency;

  String _newIdempotencyKey() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final suffix = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return 'fee-' + DateTime.now().microsecondsSinceEpoch.toString() + '-' + suffix;
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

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
                      'الرسوم والمالية',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('سياسة الرسوم وحسابات الطلاب والتحصيل.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _load,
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
                  ? Center(child: Text(_error!))
                  : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                    'تفعيل الرسوم الدراسية',
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Text(
                                    _feesEnabled
                                        ? 'سيُنشأ حساب رسوم عند تسجيل طالب جديد.'
                                        : 'الرسوم متوقفة؛ لن تُنشأ حسابات جديدة.',
                                  ),
                                  value: _feesEnabled,
                                  onChanged: _canManagePolicy && !_saving
                                      ? (value) => setState(() => _feesEnabled = value)
                                      : null,
                                ),
                                TextField(
                                  controller: _defaultAmount,
                                  enabled: _canManagePolicy && !_saving,
                                  keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'المبلغ الافتراضي لكل طالب',
                                    suffixText: _currency,
                                  ),
                                ),
                                if (_canManagePolicy)
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: ElevatedButton(
                                        onPressed: _saving ? null : _savePolicy,
                                        child: _saving
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            : const Text('حفظ سياسة الرسوم'),
                                      ),
                                    ),
                                  ),
                                if (!_canManagePolicy)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 10),
                                    child: Text(
                                      'مسؤول المالية يستطيع إدارة الحسابات والتحصيل، أما سياسة المؤسسة فيديرها مدير المؤسسة.',
                                    ),
                                  ),
                                const Padding(
                                  padding: EdgeInsets.only(top: 10),
                                  child: Text(
                                    'إيقاف الرسوم لا يحذف الحسابات أو الدفعات السابقة؛ تبقى محفوظة في السجل المالي.',
                                    style: TextStyle(color: SeasColors.muted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _yearId,
                                decoration: const InputDecoration(
                                  labelText: 'السنة الدراسية',
                                ),
                                items: _years
                                    .map(
                                      (year) => DropdownMenuItem<String>(
                                        value: year['id'] as String,
                                        child: Text(
                                          year['name'].toString() +
                                              ' • ' +
                                              year['status'].toString(),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _loading ? null : _selectYear,
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (_canOperateLedger && _feesEnabled)
                              ElevatedButton.icon(
                                onPressed: _saving || _yearId == null
                                    ? null
                                    : _applyDefaultFees,
                                icon: const Icon(Icons.playlist_add_check),
                                label: const Text('تطبيق الافتراضي على الطلاب'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'حسابات الطلاب: ' + _accounts.length.toString(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_accounts.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد حسابات رسوم لهذه السنة الدراسية.'),
                          ),
                        ..._accounts.map(_buildAccountCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildAccountCard(Map<String, dynamic> account) {
    final assessed = (account['assessed_amount'] as num).toDouble();
    final discount = (account['discount_amount'] as num).toDouble();
    final waived = (account['waived_amount'] as num).toDouble();
    final paid = (account['paid_amount'] as num).toDouble();
    final outstanding = _balance(account);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFE9F5F5),
                  child: Icon(Icons.person_outline, color: SeasColors.navy),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account['student_name'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text('الرقم الأكاديمي: ' + account['student_number'].toString()),
                    ],
                  ),
                ),
                Chip(
                  label: Text(
                    outstanding <= 0 ? 'مسدد' : 'متبقي ' + _money(outstanding),
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                Text('المستحق: ' + _money(assessed)),
                Text('الخصم: ' + _money(discount)),
                Text('الإعفاء: ' + _money(waived)),
                Text('المحصل: ' + _money(paid)),
              ],
            ),
            if (_canOperateLedger)
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => _editAssessment(account),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل الاستحقاق'),
                  ),
                  if (outstanding > 0)
                    ElevatedButton.icon(
                      onPressed: () => _collectPayment(account),
                      icon: const Icon(Icons.payments_outlined),
                      label: const Text('تحصيل دفعة'),
                    ),
                ],
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('سجل الدفعات (' +
                  (_paymentsByAccount[account['id']]?.length ?? 0).toString() +
                  ')'),
              children: (_paymentsByAccount[account['id']] ?? []).isEmpty
                  ? [const ListTile(title: Text('لا توجد دفعات مسجلة.'))]
                  : (_paymentsByAccount[account['id']] ?? []).map((payment) {
                      final isReversal = payment['reversal_of'] != null;
                      final isReversed = !isReversal &&
                          (_paymentsByAccount[account['id']] ?? []).any(
                            (row) => row['reversal_of'] == payment['id'],
                          );
                      final amount = (payment['amount'] as num).toDouble();
                      final method = switch (payment['payment_method'] as String) {
                        'cash' => 'نقداً',
                        'bank' => 'بنك',
                        'transfer' => 'حوالة',
                        'other' => 'أخرى',
                        _ => 'غير محدد',
                      };
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          isReversal ? Icons.undo : Icons.receipt_long_outlined,
                        ),
                        title: Text(
                          (isReversal ? 'قيد عكسي: ' : 'دفعة: ') + _money(amount),
                        ),
                        subtitle: Text(method + ' • ' +
                            (payment['received_at']?.toString() ?? '')),
                        trailing: _canOperateLedger && !isReversal && !isReversed
                            ? TextButton(
                                onPressed: () => _reversePayment(payment),
                                child: const Text('عكس الدفعة'),
                              )
                            : (isReversed
                                ? const Chip(label: Text('معكوسة'))
                                : null),
                      );
                    }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
