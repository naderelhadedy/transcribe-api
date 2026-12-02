# Roadmap: ideas from an LLM-serving backend job posting

Source: a Senior Backend Engineer posting for an AI inference platform. Its focus
(an authenticated gateway in front of inference backends, streaming, admission
control, metering) maps closely onto this project.

Items are in the suggested build order.

---

## 1. Make the API OpenAI-compatible

vLLM already serves `POST /v1/audio/transcriptions` in the OpenAI format
(Whisper-style models). Shape this service's endpoint the same way:

- [x] Use the OpenAI field names: `file`, `model`, `language`,
      `response_format`, `stream`.
- [x] Return errors in OpenAI's format
      (`{"error": {"message", "type", "code"}}`) rather than FastAPI's default
      `{"detail": ...}`.

Result: OpenAI SDKs work against this API with only the `base_url` changed. The
service becomes an authenticated gateway in front of vLLM.

## 2. Stream over SSE and handle client disconnects

vLLM supports `stream=true` for transcriptions.

- [ ] In `vllm.py`, use `httpx.AsyncClient.stream(...)` and pass the chunks
      through as a `StreamingResponse` (`text/event-stream`).
- [ ] Check `await request.is_disconnected()` and close the upstream stream
      when the client leaves, so the GPU stops working for nobody.
- [ ] Decide what a stream that fails halfway sends: an error event, then
      `[DONE]`.

## 3. Backpressure and admission control

Request cost varies a lot: a 10-second clip and a 1-hour file are very
different loads.

- [ ] Use an `asyncio.Semaphore` to cap concurrent requests to vLLM, with a
      short wait. If that fills up, return `429` or `503` with a `Retry-After`
      header.
- [ ] Reject oversized files early. `await audio.read()` in `endpoints.py`
      loads the whole file into memory, so enforce a maximum size and duration
      and stream the upload instead.
- [ ] Optional: weight the admission limit by audio duration rather than
      request count.

## 4. Per-tenant rate limiting and usage metering

The Auth0 token's `azp` claim (the calling app's client ID) identifies the
caller. Use it as the tenant key.

- [ ] Meter audio seconds processed per caller (like "token-based metering",
      with seconds as the unit).
- [x] Rate-limit by caller with a Redis token bucket: 6 requests per minute,
      refilled 1 every 10 seconds (`src/app/ratelimit.py`).

## 5. Timeouts, retries and idempotency

- [ ] Set separate connect, read and total timeouts on the vLLM client.
- [ ] Retry only when it's safe, such as connection errors before any output
      was sent. Don't retry after streaming has started, or the client gets
      duplicate output ("failover without duplicating billing or output").
- [ ] Accept an `Idempotency-Key` header so client retries don't get processed
      and billed twice.

## 6. Tests

- [ ] pytest with `respx` to mock vLLM. Cover streaming, a disconnect
      mid-stream, upstream timeouts and `429` paths.
- [ ] Add Testcontainers once Redis is in.

## 7. Latency metrics

- [ ] Time-to-first-segment (the speech equivalent of TTFT).
- [ ] Real-time factor (processing time ÷ audio duration).
- [ ] Queue wait time.

---

## Not worth doing here (for now)

- **Go or Node.js, gRPC, Stripe:** they don't fit a single Python service.
- **Routing across multiple vLLM backends:** only once more than one runs.
- **S3/R2 storage:** only if async jobs are added for long files
  ("upload, get a job ID, poll").
