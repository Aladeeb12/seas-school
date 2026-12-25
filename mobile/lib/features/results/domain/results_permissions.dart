abstract final class ResultsPermissions {
  static const _viewers = {
    'institution_admin',
    'school_admin',
    'teacher',
    'exam_officer',
    'student',
    'guardian',
  };

  static bool canView(Set<String> roles) =>
      roles.any(_viewers.contains);
}
