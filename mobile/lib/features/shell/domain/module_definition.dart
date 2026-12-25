import 'package:material_ui/material_ui.dart';

class ModuleDefinition {
  const ModuleDefinition({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.allowedRoles,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
  final Set<String> allowedRoles;

  bool allows(String role) => allowedRoles.contains(role);
}

abstract final class ModuleCatalog {
  static const institutionAdministrators = {
    'institution_admin',
    'school_admin',
  };

  static const allModules = <ModuleDefinition>[
    ModuleDefinition(
      id: 'dashboard',
      title: 'لوحة التحكم',
      description: 'ملخص أعمال المؤسسة وتنبيهاتها.',
      icon: Icons.space_dashboard_outlined,
      allowedRoles: {
        'institution_admin','school_admin','registrar','teacher','finance',
        'exam_officer','student','guardian',
      },
    ),
    ModuleDefinition(
      id: 'students',
      title: 'الطلاب',
      description: 'ملفات الطلاب والتسجيل والانتقالات.',
      icon: Icons.groups_outlined,
      allowedRoles: {'institution_admin','school_admin','registrar'},
    ),
    ModuleDefinition(
      id: 'teachers',
      title: 'المعلمون',
      description: 'ملفات المعلمين والتكليفات الأكاديمية.',
      icon: Icons.co_present_outlined,
      allowedRoles: {'institution_admin','school_admin','registrar'},
    ),
    ModuleDefinition(
      id: 'users',
      title: 'المستخدمون والصلاحيات',
      description: 'دعوة المستخدمين وإدارة عضويات المؤسسة.',
      icon: Icons.manage_accounts_outlined,
      allowedRoles: {'institution_admin'},
    ),
    ModuleDefinition(
      id: 'subjects',
      title: 'المواد الدراسية',
      description: 'إعداد المواد المستخدمة في التكليفات والامتحانات.',
      icon: Icons.menu_book_outlined,
      allowedRoles: {'institution_admin','school_admin','teacher','exam_officer'},
    ),
    ModuleDefinition(
      id: 'academics',
      title: 'الهيكل الأكاديمي',
      description: 'السنوات الدراسية والمراحل والصفوف والمواد.',
      icon: Icons.account_tree_outlined,
      allowedRoles: {'institution_admin','school_admin','registrar','teacher'},
    ),
    ModuleDefinition(
      id: 'attendance',
      title: 'الحضور والغياب',
      description: 'متابعة حضور الطلاب ضمن النطاق المصرح.',
      icon: Icons.fact_check_outlined,
      allowedRoles: {'institution_admin','school_admin','registrar','teacher'},
    ),
    ModuleDefinition(
      id: 'assignments',
      title: 'الواجبات والتمارين',
      description: 'إدارة الواجبات والأنشطة التعليمية.',
      icon: Icons.assignment_outlined,
      allowedRoles: {'institution_admin','school_admin','teacher'},
    ),
    ModuleDefinition(
      id: 'question-bank',
      title: 'بنك الأسئلة',
      description: 'تنظيم أسئلة الاختيار المتعدد والصح والخطأ.',
      icon: Icons.library_books_outlined,
      allowedRoles: {'institution_admin','school_admin','teacher','exam_officer'},
    ),
    ModuleDefinition(
      id: 'exams',
      title: 'الامتحانات',
      description: 'إنشاء الامتحانات وجدولتها وإدارتها.',
      icon: Icons.quiz_outlined,
      allowedRoles: {'institution_admin','school_admin','teacher','exam_officer'},
    ),
    ModuleDefinition(
      id: 'omr',
      title: 'التصحيح OMR',
      description: 'استقبال أوراق الإجابة ومراجعتها وتصحيحها.',
      icon: Icons.document_scanner_outlined,
      allowedRoles: {'institution_admin','school_admin','registrar','teacher','exam_officer'},
    ),
    ModuleDefinition(
      id: 'results',
      title: 'النتائج',
      description: 'مراجعة الدرجات واعتماد النتائج المنشورة.',
      icon: Icons.assessment_outlined,
      allowedRoles: {
        'institution_admin','school_admin','teacher','exam_officer','student','guardian',
      },
    ),
    ModuleDefinition(
      id: 'fees',
      title: 'الرسوم والمالية',
      description: 'سياسات الرسوم والحسابات والدفعات.',
      icon: Icons.account_balance_wallet_outlined,
      allowedRoles: {'institution_admin','school_admin','finance'},
    ),
    ModuleDefinition(
      id: 'reports',
      title: 'التقارير',
      description: 'تقارير أكاديمية ومالية وتشغيلية.',
      icon: Icons.bar_chart_outlined,
      allowedRoles: {
        'institution_admin','school_admin','registrar','teacher','finance','exam_officer',
      },
    ),
    ModuleDefinition(
      id: 'portal',
      title: 'بوابة الطالب وولي الأمر',
      description: 'النتائج والحضور والبيانات المسموح بعرضها.',
      icon: Icons.school_outlined,
      allowedRoles: {'student','guardian'},
    ),
    ModuleDefinition(
      id: 'settings',
      title: 'إعدادات المؤسسة',
      description: 'بيانات المؤسسة والسياسات والتفضيلات.',
      icon: Icons.settings_outlined,
      allowedRoles: institutionAdministrators,
    ),
  ];

  static const platformModules = <ModuleDefinition>[
    ModuleDefinition(
      id: 'platform',
      title: 'إدارة المنصة',
      description: 'إدارة المؤسسات وخدمات المنصة العامة.',
      icon: Icons.admin_panel_settings_outlined,
      allowedRoles: {
        'platform_super_admin','platform_ops_admin','billing_manager','support_agent',
      },
    ),
  ];
}
