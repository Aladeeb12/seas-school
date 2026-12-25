from fastapi import APIRouter, HTTPException, status

router = APIRouter(tags=["system"])


@router.get("/health", summary="Liveness probe")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "seas-school-api"}


@router.get("/ready", summary="Readiness probe")
def readiness() -> None:
    # Deliberately fail closed until the real database dependency is wired.
    raise HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="Database readiness is not configured.",
    )
