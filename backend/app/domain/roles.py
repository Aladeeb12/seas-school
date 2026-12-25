from enum import StrEnum


class InstitutionRole(StrEnum):
    INSTITUTION_ADMIN = "institution_admin"
    SCHOOL_ADMIN = "school_admin"
    REGISTRAR = "registrar"
    TEACHER = "teacher"
    FINANCE = "finance"
    EXAM_OFFICER = "exam_officer"
    STUDENT = "student"
    GUARDIAN = "guardian"


ROLE_PERMISSIONS: dict[InstitutionRole, frozenset[str]] = {
    InstitutionRole.INSTITUTION_ADMIN: frozenset(
        {
            "institution.manage",
            "students.manage",
            "teachers.manage",
            "finance.manage",
            "attendance.manage",
            "exams.manage",
            "results.publish",
            "reports.view",
        }
    ),
    InstitutionRole.SCHOOL_ADMIN: frozenset(
        {
            "students.manage",
            "teachers.manage",
            "attendance.manage",
            "exams.manage",
            "results.publish",
            "reports.view",
        }
    ),
    InstitutionRole.REGISTRAR: frozenset(
        {
            "students.manage",
            "guardians.manage",
            "academic.view",
            "reports.students",
        }
    ),
    InstitutionRole.TEACHER: frozenset(
        {
            "classes.assigned.view",
            "attendance.assigned.manage",
            "assignments.assigned.manage",
            "exams.assigned.manage",
            "results.assigned.view",
        }
    ),
    InstitutionRole.FINANCE: frozenset(
        {"finance.view", "finance.manage", "reports.finance"}
    ),
    InstitutionRole.EXAM_OFFICER: frozenset(
        {
            "question_bank.manage",
            "exams.manage",
            "grading.manage",
            "results.publish",
        }
    ),
    InstitutionRole.STUDENT: frozenset({"portal.self.view"}),
    InstitutionRole.GUARDIAN: frozenset({"portal.linked_students.view"}),
}


def role_allows(role: InstitutionRole, permission: str) -> bool:
    return permission in ROLE_PERMISSIONS[role]


def platform_role_allows_institution_operation(
    _platform_role: str,
    _permission: str,
) -> bool:
    """Platform roles never inherit institution operational permissions."""
    return False
