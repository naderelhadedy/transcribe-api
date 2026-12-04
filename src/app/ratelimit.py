"""Per-caller rate limit with a token bucket, kept in Redis.

Each caller has a bucket of LIMIT tokens that refills at LIMIT tokens per minute
(3 per minute: 1 token every 20 seconds). A request takes one token; an empty
bucket means 429. Unlike counting per clock minute, a caller can never burst past
LIMIT, even across a minute boundary.
"""

import logging
import time

import redis.asyncio as redis
from fastapi import Depends, HTTPException, status

from app.auth.jwt import validate_token
from app.config import get_settings

logger = logging.getLogger(__name__)

settings = get_settings()
LIMIT = settings.rate_limit_per_minute  # bucket size, and tokens added per minute
REFILL_PER_SECOND = LIMIT / 60

# Short timeouts: if Redis is down, fail fast and let the request through.
_redis = redis.from_url(settings.redis_url, socket_connect_timeout=1, socket_timeout=1)

# Runs inside Redis as one step, so two requests at the same moment can't both
# take the same token. Tokens are refilled on read, from the time since the last
# request: nothing runs in the background.
#   KEYS[1]: the caller's bucket, a hash with "tokens" and "time"
#   ARGV: bucket size, tokens added per second, current time (seconds)
#   Returns {1, 0} when allowed, {0, seconds until a token is back} when not.
_TAKE_TOKEN = _redis.register_script("""
local size = tonumber(ARGV[1])
local rate = tonumber(ARGV[2])
local now = tonumber(ARGV[3])

local bucket = redis.call("HMGET", KEYS[1], "tokens", "time")
local tokens = tonumber(bucket[1]) or size  -- unknown caller: full bucket
local last = tonumber(bucket[2]) or now

tokens = math.min(size, tokens + (now - last) * rate)

local allowed = 0
if tokens >= 1 then
  tokens = tokens - 1
  allowed = 1
end

redis.call("HSET", KEYS[1], "tokens", tostring(tokens), "time", tostring(now))
-- Once the bucket would be full again, the key can go: no key means a full bucket.
redis.call("EXPIRE", KEYS[1], math.ceil(size / rate))

if allowed == 1 then
  return {1, 0}
end
return {0, math.ceil((1 - tokens) / rate)}
""")


async def rate_limit(claims: dict = Depends(validate_token)) -> dict:
    """Check the token, then take one from its caller's bucket."""
    # Auth0 M2M tokens: azp is the calling application's client ID.
    caller = claims.get("azp") or claims.get("sub")

    try:
        allowed, retry_after = await _TAKE_TOKEN(
            keys=[f"ratelimit:{caller}"],
            args=[LIMIT, REFILL_PER_SECOND, time.time()],
        )
    except redis.RedisError:
        logger.warning("Redis unavailable: request allowed without a rate-limit check")
        return claims

    if not allowed:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"Rate limit exceeded: {LIMIT} requests per minute",
            headers={"Retry-After": str(retry_after)},
        )
    return claims


async def close() -> None:
    """Close the Redis connections. Called when the app shuts down."""
    await _redis.aclose()
