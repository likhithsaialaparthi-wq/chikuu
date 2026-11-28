"""Make a real, phone-friendly 3D model (GLB) of a Chikuu character from its Gemini reference views.

Uses the free public Hugging Face demo of Microsoft TRELLIS (community copy) through gradio_client:
several views in, one textured GLB out, already simplified for phones.
The images are uploaded to that public demo. It has a daily GPU quota, so a run can be queued or refused.

    python make_3d.py <views folder> <output folder> [--hf-token TOKEN] [--seed 1] [--simplify 0.95] [--texture 1024]

Views folder: surya_1_front.png (required), surya_2_side.png, surya_3_back.png, surya_4_three_quarter.png.
(Hunyuan3D-2's public demo was tried first on 28 Nov 2026; its texture step failed on the server.)
"""
import argparse
import os
import shutil
import sys
import time
from pathlib import Path

from gradio_client import Client, handle_file

SPACE = "trellis-community/TRELLIS"
VIEW_FILES = ["surya_1_front.png", "surya_2_side.png", "surya_3_back.png", "surya_4_three_quarter.png"]


def as_path(f):
    if isinstance(f, (str, Path)):
        return Path(f)
    if isinstance(f, dict):
        return Path(f.get("path") or f.get("value") or "")
    raise TypeError(f"unexpected file result {type(f)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("views")
    ap.add_argument("out")
    ap.add_argument("--hf-token-file", default=str(Path.home() / "Downloads" / "chikuu-3d" / "hf_token.txt"),
                    help="text file holding a Hugging Face token (bigger GPU quota); never commit it")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--simplify", type=float, default=0.95, help="share of faces removed (0.95 = keep 5%%)")
    ap.add_argument("--texture", type=int, default=1024, help="texture size in pixels (512 or 1024 for phones)")
    ap.add_argument("--algo", default="stochastic", choices=["stochastic", "multidiffusion"])
    ap.add_argument("--name", default="surya")
    args = ap.parse_args()

    views = [Path(args.views) / f for f in VIEW_FILES if (Path(args.views) / f).exists()]
    if not views or views[0].name != VIEW_FILES[0]:
        sys.exit(f"Need at least {VIEW_FILES[0]} in {args.views}")
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    print(f"Connecting to {SPACE} ...", flush=True)
    kw = {"verbose": False, "httpx_kwargs": {"timeout": 300}}
    token_file = Path(args.hf_token_file)
    token = os.environ.get("HF_TOKEN") or (token_file.read_text(encoding="utf-8").strip() if token_file.exists() else "")
    if token:
        kw["token"] = token
        print("  using your Hugging Face token (bigger quota)", flush=True)
    else:
        print("  no Hugging Face token: anonymous quota (small, resets daily)", flush=True)
    client = Client(SPACE, **kw)

    t0 = time.time()
    print(f"Removing backgrounds on {len(views)} views ...", flush=True)
    prepped = client.predict(
        images=[{"image": handle_file(str(v)), "caption": None} for v in views],
        api_name="/preprocess_images",
    )
    print(f"  done in {time.time() - t0:.0f} s", flush=True)

    t1 = time.time()
    print("Generating the 3D model (shape + texture, a few minutes) ...", flush=True)
    result = client.predict(
        image=handle_file(str(views[0])),
        multiimages=prepped,
        seed=args.seed,
        ss_guidance_strength=7.5,
        ss_sampling_steps=12,
        slat_guidance_strength=3.0,
        slat_sampling_steps=12,
        multiimage_algo=args.algo,
        mesh_simplify=args.simplify,
        texture_size=args.texture,
        api_name="/generate_and_extract_glb",
    )
    print(f"  done in {time.time() - t1:.0f} s", flush=True)

    video, glb_preview, glb_download = result
    saved = {}
    for label, f in (("preview", video), ("model", glb_download or glb_preview)):
        if not f:
            continue
        src = as_path(f)
        dst = out / f"{args.name}_{label}{src.suffix}"
        shutil.copyfile(src, dst)
        saved[label] = dst
        print(f"  saved {dst} ({dst.stat().st_size // 1024} KB)")
    return saved


if __name__ == "__main__":
    main()
