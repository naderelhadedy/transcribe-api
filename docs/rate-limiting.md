# Rate limiting

Each calling app (identified by its Auth0 client ID, the token's `azp` claim) may
send **3 requests per minute**: a burst of up to 3, then 1 more every 20 seconds.
Over that, the API answers `429` with a `Retry-After` header saying how many
seconds to wait.

The code is in [`src/app/ratelimit.py`](../src/app/ratelimit.py). The limit is
`rate_limit_per_minute` in [`src/app/config.py`](../src/app/config.py). The state
lives in the Redis container from [`docker/app/compose.yaml`](../docker/app/compose.yaml).

## The idea: a jar of coins

Think of each caller as having a jar that holds at most 3 coins.

- Every request costs 1 coin.
- The jar refills by itself: 1 coin every 20 seconds, but never more than 3.
- If the jar has a coin, the request goes through. If it's empty, the caller gets
  a `429` telling them how long until the next coin.

Nothing actually adds coins every 20 seconds. Redis only remembers two things per
caller: how many coins were left, and when the last request came. When a new
request arrives, the script does this:

1. **Look:** "Last time you had 1 coin, 40 seconds ago."
2. **Refill:** "40 seconds = 2 new coins, so 3 now" (capped at 3).
3. **Pay:** "Take 1 coin, so 2 left. Request allowed." (If the jar had 0,
   refuse instead.)
4. **Write down:** "2 coins, at this time," ready for the next request.

It runs inside Redis because Redis does all four steps in one go. Two requests
arriving at the same moment can't both spend the last coin.

This approach is called a **token bucket** (coins = tokens, jar = bucket).

## Where the script runs

The script isn't run in the container's shell. It's a small program in a
language called **Lua**, and Redis has a Lua interpreter built in. The app sends
the script to Redis over its normal network connection, the same way it sends any
Redis command. Redis runs it inside its own server process and sends back the
answer.

```
Python app ──(network: "run this script with these values")──► Redis server
                                                                  runs the Lua code
Python app ◄──────────────(answer: {1, 0} or {0, 8})────────────── 
```

Inside the script, plain Lua (variables, `if`, maths) runs as ordinary code.
`redis.call(...)` runs a real Redis command, the same commands you could type into
`redis-cli`.

## The script, step by step

### Inputs (the values Python sent)

```lua
local size = tonumber(ARGV[1])   -- jar size: 3
local rate = tonumber(ARGV[2])   -- coins per second: 0.05
local now  = tonumber(ARGV[3])   -- current time in seconds
```

`local x = ...` creates a variable. `ARGV` is the list of values Python passed in,
and `ARGV[1]` is the first one (Lua counts from 1, not 0). `tonumber` turns text
into a number.

### 1. Look: "how many coins, and when?"

```lua
local bucket = redis.call("HMGET", KEYS[1], "tokens", "time")
local tokens = tonumber(bucket[1]) or size
local last   = tonumber(bucket[2]) or now
```

`redis.call("HMGET", ...)` runs the Redis command `HMGET`, which reads two fields
from the caller's record. `KEYS[1]` is the record's name, such as
`ratelimit:abc123`. In `redis-cli` it would be:

```
HMGET ratelimit:abc123 tokens time
1) "1"
2) "1000"
```

`or size` / `or now` means: if nothing is stored (a new caller), use a full jar
and "now".

### 2. Refill: "add the coins earned since then"

```lua
tokens = math.min(size, tokens + (now - last) * rate)
```

`(now - last) * rate` is the seconds passed × 0.05, which gives the coins earned.
Those are added to the old count, and `math.min(size, ...)` caps it at 3. This
step is plain maths: no Redis command.

### 3. Pay: "take 1 coin if there is one"

```lua
local allowed = 0
if tokens >= 1 then
  tokens = tokens - 1
  allowed = 1
end
```

`allowed` starts as "no" (0). If there's a whole coin, take it and set it to
"yes" (1). Lua writes `if ... then ... end` where Python writes `if ...:` with
indentation.

### 4. Write down: "save the count and the time"

```lua
redis.call("HSET", KEYS[1], "tokens", tostring(tokens), "time", tostring(now))
redis.call("EXPIRE", KEYS[1], math.ceil(size / rate))
```

Two more Redis commands. In `redis-cli` they'd be:

```
HSET   ratelimit:abc123 tokens 2 time 1040
EXPIRE ratelimit:abc123 60
```

`HSET` saves the two fields. `EXPIRE` deletes the record after 60 seconds without
requests, because an empty record means "full jar" anyway. `tostring` turns the
numbers back into text for storage.

### Answer

```lua
if allowed == 1 then
  return {1, 0}
end
return {0, math.ceil((1 - tokens) / rate)}
```

`{1, 0}` is a list meaning "allowed, wait 0". Otherwise it returns
`{0, seconds}`, meaning "refused, wait this long". `math.ceil` rounds up to whole
seconds. Python receives the list as `allowed, retry_after`, and `retry_after`
becomes the `Retry-After` header.

## How Python sends it

```python
_TAKE_TOKEN = _redis.register_script("""...the Lua code...""")

allowed, retry_after = await _TAKE_TOKEN(
    keys=["ratelimit:abc123"],                  # → KEYS[1]
    args=[3, 0.05, time.time()],                # → ARGV[1], ARGV[2], ARGV[3]
)
```

The first time, the Redis library sends the whole script text, and Redis
remembers it. After that it sends only a short ID for the script plus the values,
so the script text isn't resent on every request.

## Seeing it yourself, once deployed

On the app instance, you can open `redis-cli` inside the Redis container and look
at a caller's jar:

```bash
cd /opt/transcribe-api/docker/app
docker compose exec redis redis-cli KEYS 'ratelimit:*'           # list callers
docker compose exec redis redis-cli HGETALL ratelimit:<client_id> # coins + time
docker compose exec redis redis-cli TTL ratelimit:<client_id>     # seconds until it expires
```

Here `docker compose exec` is what uses the container's shell: it runs
`redis-cli` inside the Redis container so you can look. The rate-limit script
itself never uses a shell. It always arrives over the app's connection to Redis.
