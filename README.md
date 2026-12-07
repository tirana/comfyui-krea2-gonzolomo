# comfyui-krea2-gonzolomo

RunPod serverless ComfyUI worker (`rpc_handler.py`). One Dockerfile builds one
image per model variant listed in `variants.json`; the workflow builds every
enabled variant one after another and pushes each as
`ghcr.io/<repo>:<tag>`. There is no `:latest`; pin each endpoint to its tag.
Each build is also pushed as `<tag>-<commit>-<run>` (e.g.
`minimax-h3-image-int8-0264473-42`), which never moves: pin an endpoint to that to
keep it on one build while `<tag>` follows the newest.
Which variants build on push is the `enabled` flag in `variants.json`; the
others stay listed with `"enabled": false`. Models tried and then removed are
listed in the chainlit repository's `models/TRIED.md`.
A variant's optional `loras` list is downloaded into `models/loras`.

| Tag | UNET (`models/unet`) | Text encoder (`models/clip`) | VAE (`models/vae`) | Sampler |
|---|---|---|---|---|
| `krea2-gonzalomo-v5` | `gonzaLomoKrea2_v50_fp8.safetensors` (GonzaLomo Krea 2 v5.0, fp8, Civitai) | `qwen3vl_4b_bf16.safetensors` (bf16 rather than fp8, for better image quality) | `qwen_image_vae.safetensors` | Krea 2 |
| `krea2-gonzalomo-v5-opt-rtx5090` | as `krea2-gonzalomo-v5`, plus SageAttention 2.2.0 built for the RTX 5090, and Impact Pack 9.3.1 / Impact Subpack 1.3.6 with `models/ultralytics/bbox/face_yolov8m.pt` for FaceDetailer | `qwen3vl_4b_bf16.safetensors` | `qwen_image_vae.safetensors` | Krea 2 |
| `krea2-gonzalomo-v5-opt-rtx4090` | as `krea2-gonzalomo-v5`, plus SageAttention 2.2.0 built for the RTX 4090 (no FaceDetailer) | `qwen3vl_4b_bf16.safetensors` | `qwen_image_vae.safetensors` | Krea 2 |
| `moss-jib-mix-v2` | `Jib_Mix_Moss_V2_H_int8_00001_.safetensors` (Jib Mix Moss Realistic V2, int8, Civitai) | `qwen3.5_9b_int8_convrot.safetensors` (Comfy-Org MOSS-Image) | `flux2-vae.safetensors` (Comfy-Org MOSS-Image) | er_sde, 4–12 steps, cfg 1 (8-step LoRA merged in; the author's `bong_tangent` scheduler is a custom node, not core ComfyUI) |
| `minimax-h3-image-int8` | `minimax_h3_image_pruned_int8_convrot.safetensors` (MiniMax H3 Image, the pruned 33.1B, int8 ConvRot, Comfy-Org) | `qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors` (Comfy-Org MiniMax-H3-Image; the same Qwen3-VL 32B encoder as H3 video) | `minimax_h3_image_vae_fp16.safetensors` (Comfy-Org MiniMax-H3-Image; the H3 video VAE does not work) | 6 steps, cfg 1, no negative prompt (step- and CFG-distilled) |

Qwen-Image 2.1 variants load the text encoder with `CLIPLoader` (type
`qwen_image`) and encode with `TextEncodeQwenImage21`; the same files cover
text-to-image and image edit.

MiniMax H3 Image (`minimax-h3-image-int8`) needs ComfyUI v0.45.0 or newer
(native support). One checkpoint does text-to-image and editing with up to 16
reference images. The image leaves out the optional prompt expander
(`qwen3.8_27b_minimax_h3_image_pe_*`). The int8 model (19.5 GiB), the nvfp4
text encoder (14.6 GiB) and the VAE (1.1 GiB) come to about 35 GiB; ComfyUI
can unload the encoder before sampling, so the peak is lower. H3 video, which has
the same model size, peaked at 27–32 GB on a 32 GB RTX 5090 in published tests.

The image uses PyTorch built for CUDA 13 (cu130), which ComfyUI's comfy_kitchen
CUDA/Triton kernels need (with cu128 they are disabled and int8/fp8 models run
on the slow eager path). CUDA 13 needs an NVIDIA driver 580 or newer, so set
each endpoint's allowed CUDA versions to 13.0 in RunPod.

ComfyUI is pinned by `COMFYUI_VERSION` in the Dockerfile. Keep it on the latest
published release (https://github.com/Comfy-Org/ComfyUI/releases/latest) and
bump it when a new one ships. MOSS Image needs v0.42.0 or newer, MiniMax H3
Image v0.45.0 or newer.

`krea2-gonzalomo-v5-opt-rtx5090` and `krea2-gonzalomo-v5-opt-rtx4090` are
speed tests of GonzaLomo v5 on an RTX 5090 (32 GB) and an RTX 4090 (24 GB).
Four optional `variants.json` fields set them up:
- `optimized`: SageAttention 2 compiled from source in a CUDA devel stage that
  only these variants pull, plus Python bytecode compiled at build time;
- `target_arch`: the GPU SageAttention is compiled for (`12.0` when left out,
  the RTX 5090; `8.9` the RTX 4090). The wheel runs only on that GPU;
- `detailer`: Impact Pack and Subpack at pinned tags and the face detector,
  checked by SHA256, then ComfyUI's `--quick-test-for-ci` and a CPU load of the
  detector during the build;
- `comfyui_args`: ComfyUI's launch flags (`--reserve-vram 2` when left out).
  `rpc_handler.py` reads them from the `COMFYUI_ARGS` environment variable, so
  setting `COMFYUI_ARGS` on the endpoint changes them without a rebuild:
  `--reserve-vram 2` gives v5's own setup on the 5090, and leaving out
  `--use-sage-attention` turns SageAttention off.
If SageAttention 2 will not build, set `"optimized": false` and drop
`--use-sage-attention` from `comfyui_args` (ComfyUI exits at startup when the
flag is set without the package); PyPI's `sageattention` is version 1. Give the
5090 image's endpoint a 32 GB RTX 5090 and the 4090 image's a 24 GB RTX 4090,
both with CUDA 13.0. The 4090 image keeps dynamic VRAM on (no
`--disable-dynamic-vram`) and `--reserve-vram 2`, as v5 has on 24 GB, and
leaves out FaceDetailer. torch, torchvision and torchaudio are pinned for every
variant by `TORCH_VERSION`, `TORCHVISION_VERSION` and `TORCHAUDIO_VERSION` in
the Dockerfile.

To add a variant, add an entry to `variants.json`; `unets` can list several
UNETs for one image, and the workflow JSON picks one by file name. Entries with
`"enabled": false` are skipped on push but can be built on their own from
Actions → Run workflow → `variant`. Civitai URLs (civitai.com or civitai.red)
are downloaded with the `CIVITAI_TOKEN` secret. Gated Hugging Face repos need
the `HF_TOKEN` secret: a read token from an account that accepted the model's
license on its Hugging Face page.
