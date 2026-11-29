# vLLM server for CohereLabs/cohere-transcribe-arabic-07-2026.
# Official vLLM image, extended with the audio dependencies it does not include
# (pattern from the vLLM Docker docs). Version 0.19.0 follows the model page.
FROM vllm/vllm-openai:v0.19.0

# Audio support, as listed on the model page: the vllm[audio] extra plus librosa.
# NOTE: the vllm version must match the base image, so only the extras get installed.
RUN uv pip install --system "vllm[audio]==0.19.0" "librosa==1.0.1"
