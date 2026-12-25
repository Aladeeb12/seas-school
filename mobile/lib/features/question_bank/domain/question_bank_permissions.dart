abstract final class QuestionBankPermissions {
  static const _creators = {
    'institution_admin',
    'school_admin',
    'teacher',
    'exam_officer',
  };
  static const _sharedManagers = {
    'institution_admin',
    'school_admin',
    'exam_officer',
  };

  static bool canCreate(Set<String> roles) =>
      roles.any(_creators.contains);

  static bool canManageShared(Set<String> roles) =>
      roles.any(_sharedManagers.contains);
}
