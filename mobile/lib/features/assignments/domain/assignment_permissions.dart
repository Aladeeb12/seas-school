abstract final class AssignmentPermissions {
  static const _managers = {'institution_admin', 'school_admin'};
  static const _teachers = {'institution_admin', 'school_admin', 'teacher'};

  static bool canManageAll(Set<String> roles) =>
      roles.any(_managers.contains);

  static bool canWork(Set<String> roles) =>
      roles.any(_teachers.contains);
}
