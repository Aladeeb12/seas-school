abstract final class InstitutionSettingsPermissions {
  static const _managers = {'institution_admin', 'school_admin'};

  static bool canManage(Set<String> roles) =>
      roles.any(_managers.contains);
}
