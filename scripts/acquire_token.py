from msal import ConfidentialClientApplication
from dotenv import dotenv_values

config = dotenv_values(".env")

authority = f"https://login.microsoftonline.com/{config.get('CLIENT_TENANT_ID')}"
SCOPE = [f"api://{config.get('API_APP_ID')}/.default"]

entra_app = ConfidentialClientApplication(
    client_id=config.get("CLIENT_APP_ID"),
    client_credential=config.get("CLIENT_SECRET"),
    authority=authority
)

token_obj = entra_app.acquire_token_for_client(scopes=SCOPE)

if "access_token" in token_obj:
    print("Successfully acquired token!\n")
    print("Access Token:")
    print(token_obj["access_token"])
    print("\nToken expires in:", token_obj.get("expires_in"), "seconds")
else:
    print("Failed to acquire token")
    print(token_obj.get("error"))
    print(token_obj.get("error_description"))
