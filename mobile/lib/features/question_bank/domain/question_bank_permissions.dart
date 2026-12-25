abstract final class QuestionBankPermissions {
  static const _creators = {
    'institution_admin',
    'school_admin',
    'teacher',
    'exam_officer',
  };

  static bool canCreate(Set<String> roles) =>
      roles.any(_creators.contains);
}
