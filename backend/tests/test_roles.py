from app.domain.roles import (
    InstitutionRole,
    platform_role_allows_institution_operation,
    role_allows,
)


def test_guardian_has_only_linked_portal_permission() -> None:
    assert role_allows(InstitutionRole.GUARDIAN, "portal.linked_students.view")
    assert not role_allows(InstitutionRole.GUARDIAN, "students.manage")
    assert not role_allows(InstitutionRole.GUARDIAN, "finance.manage")


def test_teacher_is_scoped_to_assignments() -> None:
    assert role_allows(InstitutionRole.TEACHER, "classes.assigned.view")
    assert not role_allows(InstitutionRole.TEACHER, "institution.manage")
    assert not role_allows(InstitutionRole.TEACHER, "finance.manage")


def test_platform_roles_do_not_gain_school_operations() -> None:
    assert not platform_role_allows_institution_operation(
        "platform_super_admin",
        "students.manage",
    )
    assert not platform_role_allows_institution_operation(
        "platform_ops_admin",
        "exams.manage",
    )
