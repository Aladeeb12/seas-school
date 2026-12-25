abstract final class OmrPermissions {
  static const _uploaders = {
    'institution_admin',
    'school_admin',
    'registrar',
    'teacher',
    'exam_officer',
  };
  static const _reviewers = {
    'institution_admin',
    'school_admin',
    'exam_officer',
  };

  static bool canUpload(Set<String> roles) =>
      roles.any(_uploaders.contains);

  static bool canReview(Set<String> roles) =>
      roles.any(_reviewers.contains);
}
