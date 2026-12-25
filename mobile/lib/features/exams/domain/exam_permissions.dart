abstract final class ExamPermissions {
  static const _creators = {
    'institution_admin',
    'school_admin',
    'teacher',
    'exam_officer',
  };
  static const _approvers = {
    'institution_admin',
    'school_admin',
    'exam_officer',
  };

  static bool canCreate(Set<String> roles) =>
      roles.any(_creators.contains);

  static bool canApproveAndPublish(Set<String> roles) =>
      roles.any(_approvers.contains);
}
