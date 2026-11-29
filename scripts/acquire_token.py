"""Get an Auth0 access token for the transcribe API (client credentials flow).

Fill in CLIENT_ID and CLIENT_SECRET before running, and don't commit them.
"""

import http.client
import json
import sys

AUTH0_DOMAIN = "dev-de5a0qyozcpgq4s1.us.auth0.com"
AUDIENCE = "https://transcribe-api"
CLIENT_ID = ""
CLIENT_SECRET = ""

if not CLIENT_ID or not CLIENT_SECRET:
    sys.exit("Fill in CLIENT_ID and CLIENT_SECRET at the top of this script")

payload = json.dumps({
    "client_id": CLIENT_ID,
    "client_secret": CLIENT_SECRET,
    "audience": AUDIENCE,
    "grant_type": "client_credentials",
})
headers = {"content-type": "application/json"}

conn = http.client.HTTPSConnection(AUTH0_DOMAIN, timeout=10)
conn.request("POST", "/oauth/token", payload, headers)
res = conn.getresponse()
data = json.loads(res.read() or b"{}")
conn.close()

if res.status != 200:
    print("Failed to acquire token")
    print(data.get("error"))
    print(data.get("error_description"))
    sys.exit(1)

print("Successfully acquired token!\n")
print("Access Token:")
print(data["access_token"])
print("\nScope:", data.get("scope"))
print("Token expires in:", data.get("expires_in"), "seconds")
