abstract final class FeePermissions {
  static const _policyManagers = {'institution_admin', 'school_admin'};
  static const _ledgerOperators = {
    'institution_admin',
    'school_admin',
    'finance',
  };

  static bool canManagePolicy(Set<String> roles) =>
      roles.any(_policyManagers.contains);

  static bool canOperateLedger(Set<String> roles) =>
      roles.any(_ledgerOperators.contains);
}
