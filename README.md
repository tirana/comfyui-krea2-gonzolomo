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
| `krea2-gonzalomo-v5-opt-rtx4090` | `gonzaLomoKrea2_v50_fp8.safetensors` (GonzaLomo Krea 2 v5.0, fp8, Civitai), plus SageAttention 2.2.0 built for the RTX 4090 | `qwen3vl_4b_bf16.safetensors` (bf16 rather than fp8, for better image quality) | `qwen_image_vae.safetensors` | Krea 2 |
| `krea2-gonzalomo-redefined-v1-opt-rtx4090` | `GonzalomoRedefinedFp8.safetensors` (GonzaLomo ReDefined Krea 2 Fp8 v1.0, OGMustard's block merge of GonzaLomo v5 and FinePorn v7, fp8, Civitai), plus SageAttention 2.2.0 built for the RTX 4090 | `qwen3vl_4b_bf16.safetensors` | `qwen_image_vae.safetensors` | Krea 2 (the author's: euler or er_sde, 6–12 steps, cfg 1) |
| `krea2-anime-v3-opt-rtx4090` | `krea2_turbo_anime_fp8_e4m3.safetensors` (Krea2-Anime v3.0, explicit prose-capable anime Krea 2 Turbo, fp8, Civitai), plus SageAttention 2.2.0 built for the RTX 4090 | `qwen3vl_4b_bf16.safetensors` | `qwen_image_vae.safetensors` | Krea 2 (8 steps, cfg 1) |
| `qwen21-omni-v2-opt-rtx4090` | `qwen_image_2.1_int8_convrot.safetensors` (Comfy-Org Qwen 2.1 Base, int8 ConvRot) + `chatrlabs-omni-lora-v0.2-bf16` + `chatrlabs-omni-turbo-v0.2-8step-fp32` (Civitai), plus SageAttention 2.2.0 for RTX 4090 | `qwen3vl_8b_int8_convrot.safetensors` | `qwen_image_2.1_vae_bf16.safetensors` | er_sde/simple, 8 steps, cfg 1 (T2I + Edit) |
| `qwen21-ray-edit-turbo-v13-opt-rtx4090` | `ray_qwen21_edit_turbo_v13_int8_convrot.safetensors` (Ray Qwen2.1 编辑强化 turbo v1.3, edit-enhanced & unlocked, int8 ConvRot, Civitai), plus SageAttention 2.2.0 for RTX 4090 | `qwen3vl_8b_int8_convrot.safetensors` | `qwen_image_2.1_vae_bf16.safetensors` | euler_ancestral or heunpp2 / linear_quadratic, 12 steps, cfg 1 (T2I + Edit) |
| `noct-q-v4-base-opt-rtx4090` | `NoctQ_V4_int8_convrot.safetensors` (Noct Q V4.0 Base, uncensored Qwen 2.1, int8 ConvRot, Civitai), plus SageAttention 2.2.0 for RTX 4090 | `qwen3vl_8b_int8_convrot.safetensors` | `qwen_image_2.1_vae_bf16.safetensors` | euler/simple, 25 steps, cfg 3 (or cfg 1 faster; T2I + Edit) |
| `qwen21-crossfade-v1-opt-rtx4090` | `Crossfade_v1_qwen2.1_int8_convrot.safetensors` (Crossfade Qwen 2.1 v1.0, edit-retention focus, int8 ConvRot, Civitai), plus SageAttention 2.2.0 for RTX 4090 | `qwen3vl_8b_int8_convrot.safetensors` | `qwen_image_2.1_vae_bf16.safetensors` | Qwen 2.1 Base (25–40 steps; T2I + Edit) |
| `moss-jib-mix-v2` | `Jib_Mix_Moss_V2_H_int8_00001_.safetensors` (Jib Mix Moss Realistic V2, int8, Civitai) | `qwen3.5_9b_int8_convrot.safetensors` (Comfy-Org MOSS-Image) | `flux2-vae.safetensors` (Comfy-Org MOSS-Image) | er_sde, 4–12 steps, cfg 1 (8-step LoRA merged in; the author's `bong_tangent` scheduler is a custom node, not core ComfyUI) |
| `moss-gonzalomo-v2-flex-opt-rtx3090-4090` | `gonzaLomoMoss_v20_flex_int8_convrot.safetensors` (GonzaLomo MOSS v2.0 Flex, GBRX, int8 ConvRot, Civitai), plus SageAttention 2.2.0 built for the RTX 3090 and 4090 | `qwen3.5_9b_int8_convrot.safetensors` (Comfy-Org MOSS-Image) | `flux2-vae.safetensors` (Comfy-Org MOSS-Image) | res_2m / er_sde / euler, simple or beta, 10–20 steps (sweet spot ~15), cfg 1.0–2.0 (reduced DMD turbo LoRA merged in) |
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

`krea2-gonzalomo-v5-opt-rtx4090` is GonzaLomo v5 for a 24 GB RTX 4090;
`krea2-gonzalomo-redefined-v1-opt-rtx4090` is built the same way, and
`moss-gonzalomo-v2-flex-opt-rtx3090-4090` for an RTX 3090 or 4090. Three
optional `variants.json` fields set them up:
- `optimized`: SageAttention 2 compiled from source in a CUDA devel stage that
  only these variants pull, plus Python bytecode compiled at build time;
- `target_arch`: the GPUs SageAttention is compiled for (`8.9`, the RTX 4090,
  when left out; `8.6;8.9` the RTX 3090 and 4090, a longer build). The wheel
  runs only on those GPUs. `--fast fp8_matrix_mult` does nothing on a 3090,
  which has no fp8;
- `comfyui_args`: ComfyUI's launch flags (`--reserve-vram 2` when left out).
  `rpc_handler.py` reads them from the `COMFYUI_ARGS` environment variable, so
  setting `COMFYUI_ARGS` on the endpoint changes them without a rebuild:
  leaving out `--use-sage-attention` turns SageAttention off, and adding
  `--disable-dynamic-vram` turns dynamic VRAM off.
The 4090 image runs `--fast fp8_matrix_mult --use-sage-attention --reserve-vram 2`,
with dynamic VRAM on. If SageAttention 2 will not build, set `"optimized": false`
and drop `--use-sage-attention` from `comfyui_args` (ComfyUI exits at startup
when the flag is set without the package); PyPI's `sageattention` is version 1.
Give the endpoint a 24 GB RTX 4090 and CUDA 13.0. torch, torchvision and
torchaudio are pinned for every variant by `TORCH_VERSION`,
`TORCHVISION_VERSION` and `TORCHAUDIO_VERSION` in the Dockerfile.

To add a variant, add an entry to `variants.json`; `unets` can list several
UNETs for one image, and the workflow JSON picks one by file name. Entries with
`"enabled": false` are skipped on push but can be built on their own from
Actions → Run workflow → `variant`. Civitai URLs (civitai.com or civitai.red)
are downloaded with the `CIVITAI_TOKEN` secret. Gated Hugging Face repos need
the `HF_TOKEN` secret: a read token from an account that accepted the model's
license on its Hugging Face page.
