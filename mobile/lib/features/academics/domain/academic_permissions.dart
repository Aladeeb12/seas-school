abstract final class AcademicPermissions {
  static const _yearManagers = {'institution_admin', 'school_admin'};
  static const _unitManagers = {
    'institution_admin',
    'school_admin',
    'registrar',
  };

  static bool canManageYears(Set<String> roles) =>
      roles.any(_yearManagers.contains);

  static bool canManageUnits(Set<String> roles) =>
      roles.any(_unitManagers.contains);
}
