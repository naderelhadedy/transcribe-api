from fastapi import Security, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from jwt import PyJWKClient
from dotenv import dotenv_values

config = dotenv_values(".env")

TENANT_ID = config.get('CLIENT_TENANT_ID')
ISSUER = f"https://login.microsoftonline.com/{TENANT_ID}/v2.0"
JWKS_URL = f"https://login.microsoftonline.com/{TENANT_ID}/discovery/v2.0/keys"
AUDIENCE = config.get('API_APP_ID')
ROLE = "Transcribe.Access"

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

        # Check for the required App Role
        roles = payload_claims.get("roles", [])

        if ROLE not in roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Missing required role: {ROLE}"
            )
        
        return payload_claims # Return the claims if everything is valid
    
    except jwt.PyJWTError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired token"
        )
