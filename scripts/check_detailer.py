"""Build-time check for the FaceDetailer variant (DETAILER=1), on the CPU.

Loads bbox/face_yolov8m.pt through Impact Subpack's own loader, which wraps
torch.load in a weights_only safe load with an allow-list, then runs one
detection on a blank picture. A model the safe load refuses, or a broken
ultralytics install, fails the Docker build instead of the first detailer job.
If the safe load refuses the file, add face_yolov8m.pt to the Subpack's
user/default/ComfyUI-Impact-Subpack/model-whitelist.txt in the Dockerfile (the
file is pinned by SHA256 there).
"""
import os
import sys

COMFY = "/workspace/ComfyUI"
SUBPACK = os.path.join(COMFY, "custom_nodes", "ComfyUI-Impact-Subpack")
MODEL = os.path.join(COMFY, "models", "ultralytics", "bbox", "face_yolov8m.pt")

sys.path[:0] = [SUBPACK, COMFY]

from PIL import Image  # noqa: E402
from modules import subcore  # noqa: E402

model = subcore.load_yolo(MODEL)
segs = subcore.inference_bbox(model, Image.new("RGB", (640, 640)), device="cpu")
print(f"face_yolov8m.pt loads through Impact Subpack; {len(segs[0])} faces on a blank picture")
