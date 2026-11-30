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
| `krea2-gonzalomo-v4` | `gonzalomoKrea2_v40.safetensors` | `qwen3vl_4b_bf16.safetensors` (bf16 rather than fp8, for better image quality) | `qwen_image_vae.safetensors` | Krea 2 |
| `krea2-snofs-v16` | `snofs_krea_v1_6_turbo_int8_convrot.safetensors` (SNOFS Krea 2 Turbo v1.6, int8, 12.8 GB, Civitai) | `qwen3vl_4b_bf16.safetensors` | `qwen_image_vae.safetensors` | euler / simple, 8 steps, cfg 1 |
| `moss-jib-mix-v2` | `Jib_Mix_Moss_V2_H_int8_00001_.safetensors` (Jib Mix Moss Realistic V2, int8, Civitai) | `qwen3.5_9b_int8_convrot.safetensors` (Comfy-Org MOSS-Image) | `flux2-vae.safetensors` (Comfy-Org MOSS-Image) | er_sde, 4–12 steps, cfg 1 (8-step LoRA merged in; the author's `bong_tangent` scheduler is a custom node, not core ComfyUI) |
| `minimax-h3-image-int8` | `minimax_h3_image_pruned_int8_convrot.safetensors` (MiniMax H3 Image, the pruned 33.1B, int8 ConvRot, Comfy-Org) | `qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors` (Comfy-Org MiniMax-H3-Image; the same Qwen3-VL 32B encoder as H3 video) | `minimax_h3_image_vae_fp16.safetensors` (Comfy-Org MiniMax-H3-Image; the H3 video VAE does not work) | 6 steps, cfg 1, no negative prompt (step- and CFG-distilled) |
| `aisha-nsfw-v5.2-bf16` | `aisha_nsfw_v5_2_release_qwen21_turbo_bf16.safetensors` (Aisha NSFW v5.2 Release, a Qwen Image 2.1 Turbo finetune, bf16, 13.9 GB, Civitai) | `qwen3vl_8b_int8_convrot.safetensors` | `qwen_image_2.1_vae_bf16.safetensors` | not published (the samples carry no settings); Qwen Image 2.1 Turbo's own to start: euler, 8 steps, cfg 1 |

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

To add a variant, add an entry to `variants.json`; `unets` can list several
UNETs for one image, and the workflow JSON picks one by file name. Entries with
`"enabled": false` are skipped on push but can be built on their own from
Actions → Run workflow → `variant`. Civitai URLs (civitai.com or civitai.red)
are downloaded with the `CIVITAI_TOKEN` secret. Gated Hugging Face repos need
the `HF_TOKEN` secret: a read token from an account that accepted the model's
license on its Hugging Face page.
