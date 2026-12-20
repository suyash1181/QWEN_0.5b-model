# Qwen 0.5B Windows launcher

This launcher runs **Qwen2.5-0.5B-Instruct** on Windows x64. The repository name contains “MOE,” but this checkpoint is the regular dense 0.5B model, not a mixture-of-experts model.

## Start

1. Download the latest repository ZIP and extract the whole folder.
2. Double-click `start.bat`.
3. In the browser launcher, choose a model precision and turn on at most one accelerator switch.

| Choice | Weights | NPU switch |
| --- | --- | --- |
| 1 | IQ1_M, about 303 MiB | Not available for this format |
| 2 | Q2_K, about 323 MiB | Not available for this format |
| 3 | Q4_K_M, about 379 MiB | Supported on compatible Intel NPUs |
| 4 | Q8_0, about 506 MiB | Supported on compatible Intel NPUs |
| 5 | FP16, about 948 MiB | Supported on compatible Intel NPUs |
| 6 | FP32, about 1.85 GiB | Not available for this format; converted from FP16 on this PC |

The launcher detects NVIDIA graphics devices and Intel NPUs on the PC where it is running. With both switches off, it uses the CPU. The NVIDIA switch uses CUDA 13.5 and requests GPU layer offload. The Intel NPU switch uses llama.cpp's OpenVINO backend. NPU mode uses a 4,096-token context; its first load may take extra time while the model is compiled and cached. The NPU switch is disabled if Windows does not report a compatible Intel NPU or if the selected model format is unsupported.

This NPU option is for Intel NPUs. AMD Ryzen AI NPUs need a separate ONNX Runtime GenAI path, so this launcher does not activate an AMD NPU. GPU or NPU acceleration also needs the device's Windows driver.

Model files and the selected runtime download on first start and are checked by size and SHA-256. A first CUDA start downloads the CUDA build and its runtime libraries (about 630 MiB total), plus the selected model if it is missing. CPU and Intel NPU runtime downloads are smaller. Keep the launcher window open while files download and the model loads.

Each reply is capped at 512 generated tokens so a repetitive or runaway answer cannot keep the chat busy indefinitely. The launcher also uses repetition controls and lower sampling randomness to reduce loops. This is an upper limit; ordinary replies should end earlier when the model emits its end-of-turn token. Context is 32,768 tokens on CPU/CUDA and 4,096 on NPU.

See the [llama.cpp OpenVINO backend documentation](https://github.com/ggml-org/llama.cpp/blob/master/docs/backend/OPENVINO.md) for its device and model-format support. The repo ZIP contains launcher files; it does not contain the multi-hundred-megabyte model weights.


