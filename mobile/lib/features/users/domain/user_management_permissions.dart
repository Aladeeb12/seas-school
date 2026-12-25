abstract final class UserManagementPermissions {
  static bool canManage(Set<String> roles) =>
      roles.contains('institution_admin');
}
