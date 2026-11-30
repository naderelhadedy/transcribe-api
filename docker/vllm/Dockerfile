# vLLM server for CohereLabs/cohere-transcribe-arabic-07-2026.
# Official vLLM image, extended with the audio dependencies it does not include
# (pattern from the vLLM Docker docs).
#
# Version 0.25.1, not the 0.19.0 on the model page: the model's config.json has
# model_type `cohere_asr` and no auto_map, so loading it needs transformers>=5.4.0,
# where that type is built in. vLLM 0.19.0 requires transformers<5; vLLM 0.24.0+
# requires transformers>=5.5.3. 0.25.1 is the first patch release after the
# Arabic model came out (2026-07-07).
FROM vllm/vllm-openai:v0.25.1

# Audio support, as listed on the model page: the vllm[audio] extra plus librosa.
# NOTE: the vllm version must match the base image, so only the extras get installed.
RUN uv pip install --system "vllm[audio]==0.25.1" "librosa==1.0.1"
