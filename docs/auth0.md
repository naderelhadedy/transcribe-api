# Auth0 M2M Access for Callers

Callers are other services, not people. As the service owner, you create a Machine to Machine (M2M) application for each caller inside your Auth0 tenant. That application is the caller's identity. The caller just receives its credentials and calls the token endpoint over HTTP (the client credentials flow), without signing up anywhere or logging into anything.

## One-time setup (owner)

1. **Create the API.** In **Applications → APIs → + Create API**, use the identifier `https://transcribe-api` and signing algorithm `RS256`. The identifier is the token's `audience`, it must match `AUDIENCE` in `src/app/auth/jwt.py`, and it can't be changed later.
2. **Add the permission.** On that API's **Permissions** tab, add `transcribe:access`.

## Adding a caller (owner)

1. **Create the app.** In **Applications → Applications → + Create Application**, choose **Machine to Machine**.
2. **Authorize it on your API.** Pick the transcribe API (not the Auth0 Management API, which would let the caller administer your tenant) and tick `transcribe:access`. To change this later, use the API's **Machine to Machine Applications** tab.
3. **Test it.** Paste the app's client ID and secret into `scripts/acquire_token.py` and run it. The printed scope should be `transcribe:access`. Blank the values again before committing.

## What you give each caller

| Item | Value | Secret? |
| --- | --- | --- |
| Token URL | `https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token` | No |
| `client_id` | From the caller's M2M app | No, it's an identifier |
| `client_secret` | From the caller's M2M app | **Yes** |
| `audience` | `https://transcribe-api` | No |
| API base URL | `http://<app_public_ip>:8000` for now (plain HTTP, testing only) | No |
| API contract | OpenAI-compatible `POST /v1/audio/transcriptions` with multipart form fields `file` (the audio), `model` (`CohereLabs/cohere-transcribe-arabic-07-2026`) and optional `language` (default `ar`), plus the `Authorization: Bearer <token>` header. The OpenAI SDK works with `base_url` set to `<API base URL>/v1` and the token as `api_key`. | No |
| Usage rules | Reuse the token until `expires_in` runs out (86400 s, i.e. 24 h, by default). On a `401`, get a new token once and retry. A `403` means the app lacks `transcribe:access`, so retrying won't help. | No |

The token request is a JSON POST with `grant_type=client_credentials`, `client_id`, `client_secret` and `audience`. Auth0 puts every permission you granted that app into the token automatically, so the caller doesn't need to know or send `transcribe:access`.

In practice this is a short handover note plus one secret sent separately.

## How the API checks tokens

`src/app/auth/jwt.py` verifies the signature against the tenant's public keys (`/.well-known/jwks.json`). It then checks the issuer (`https://dev-de5a0qyozcpgq4s1.us.auth0.com/`, with the trailing slash), the audience and the expiry. Any failure returns `401`. A valid token without `transcribe:access` returns `403`.

## How to handle it as the owner

- **One M2M app per caller.** Each one gets its own `sub` in the token. You can then see who called in your logs, and revoke or rotate one caller without breaking the others.
- **Send the secret over a private channel.** Use a password manager share or a one-time secret link, not plain email or chat. Send the other values any way you like.
- **Never commit a secret.** That includes the test values in `scripts/acquire_token.py`. If one leaks, rotate it.
- **Rotation.** Auth0 can rotate a client's secret from the app's **Credentials** tab. Agree with each caller how you'll send them a new one.
- **Check your plan's limits.** The free plan limits how many applications you can create and how many M2M tokens Auth0 issues per month. Check the current numbers on Auth0's pricing page. Callers reusing tokens until they expire keeps the token count low. Once you hit the app limit, you'd need a paid plan, or callers sharing an app, which costs you the per-caller tracking.
