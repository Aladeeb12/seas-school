from fastapi import APIRouter

from app.api.v1.auth import router as auth_router
from app.api.v1.health import router as health_router
from app.api.v1.institutions import router as institutions_router
from app.api.v1.members import router as members_router

api_router = APIRouter()
api_router.include_router(health_router)
api_router.include_router(auth_router)
api_router.include_router(institutions_router)
api_router.include_router(members_router)
