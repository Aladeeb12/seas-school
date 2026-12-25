abstract final class AttendancePermissions {
  static const _recorders = {'institution_admin', 'school_admin', 'registrar', 'teacher'};
  static const _institutionManagers = {'institution_admin', 'school_admin', 'registrar'};
  static bool canRecord(Set<String> roles) => roles.any(_recorders.contains);
  static bool canManageAllUnits(Set<String> roles) => roles.any(_institutionManagers.contains);
}
