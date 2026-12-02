from fastapi import Security, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from jwt import PyJWKClient

from app.config import get_settings

settings = get_settings()
AUDIENCE = settings.auth0_audience

# Auth0 issuer always ends with a trailing slash
ISSUER = f"https://{settings.auth0_domain}/"
JWKS_URL = f"{ISSUER}.well-known/jwks.json"
PERMISSION = "transcribe:access"

# Create a JWKS client (it will automatically cache the keys)
jwk_client = PyJWKClient(JWKS_URL)

def validate_token(credentials: HTTPAuthorizationCredentials = Security(HTTPBearer())):
    token = credentials.credentials
    try:
        # Get the signing key from the JWKS endpoint
        signing_key = jwk_client.get_signing_key_from_jwt(token).key

        # Decode and validate the JWT
        payload_claims = jwt.decode(
            token,
            signing_key,
            algorithms=["RS256"],
            audience=AUDIENCE,
            issuer=ISSUER,
            options={
                "verify_signature": True,
                "verify_exp": True,
                "verify_nbf": True,
                "verify_iat": True,
                "verify_aud": True,
                "verify_iss": True,
            }
        )
    except jwt.PyJWTError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired token"
        )

    # Auth0 puts granted permissions in "scope" (space-separated)
    granted = set(payload_claims.get("scope", "").split())

    if PERMISSION not in granted:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Missing required permission: {PERMISSION}"
        )

    return payload_claims # Return the claims if everything is valid
