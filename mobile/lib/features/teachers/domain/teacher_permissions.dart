abstract final class TeacherPermissions {
  static const _profileManagers = {
    'institution_admin',
    'school_admin',
    'registrar',
  };
  static const _assignmentManagers = {
    'institution_admin',
    'school_admin',
  };

  static bool canManageProfiles(Set<String> roles) =>
      roles.any(_profileManagers.contains);

  static bool canManageAssignments(Set<String> roles) =>
      roles.any(_assignmentManagers.contains);
}
