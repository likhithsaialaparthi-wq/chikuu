"""Builds a notebook that turns Akka's Gemini views into a textured 3D model with Tencent Hunyuan3D-2mv (multi-view
shape) + Hunyuan3D-2 paint (texture) on a free cloud GPU, for Google Colab or Kaggle.

The four views are embedded in the notebook (base64), so the user only uploads the .ipynb and presses Run all.
Kaggle refuses notebooks over 1 MB, so the Kaggle build embeds smaller WebP images (512 px; the model works at 512).
API calls follow the official repo's examples (examples/shape_gen_multiview.py, examples/textured_shape_gen_multiview.py,
examples/fast_texture_gen_multiview.py, gradio_app.py) as read on 28 Nov 2026.

Run:  python tools3d/colab/make_akka_notebook.py <folder with front.png back.png side.png side_mirror.png> [--kaggle]
Out:  tools3d/colab/akka_3d.ipynb (Colab) or tools3d/colab/akka_3d_kaggle.ipynb (Kaggle)
"""
import base64
import io
import json
import pathlib
import sys

from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
src = pathlib.Path(sys.argv[1])
KAGGLE = "--kaggle" in sys.argv[2:]
ROOT = "/kaggle/working" if KAGGLE else "/content"


def encode(path):
    if not KAGGLE:
        return base64.b64encode(path.read_bytes()).decode()
    im = Image.open(path).convert("RGBA").resize((512, 512), Image.LANCZOS)
    buf = io.BytesIO()
    im.save(buf, "WEBP", quality=92, method=6)
    return base64.b64encode(buf.getvalue()).decode()


imgs = {k: encode(src / f"{k}.png") for k in ["front", "back", "side", "side_mirror"]}


def md(text):
    return {"cell_type": "markdown", "metadata": {}, "source": text}


def code(text):
    return {"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [], "source": text}


if KAGGLE:
    intro = md(
        "# Akka in 3D (Hunyuan3D-2mv on a free Kaggle GPU)\n\n"
        "1. Right panel → **Session options** (or **Settings** menu): **Accelerator → GPU T4 x2** (or GPU P100), "
        "and **Internet → On** (needs a phone-verified Kaggle account).\n"
        "2. **Run All** (top bar), then wait about 15–25 minutes (most of it is the one-time download and setup).\n"
        "3. At the end, open the right panel **Output** (`/kaggle/working`) and download `akka_shape.glb` (shape only) "
        "and `akka.glb` (with colours), or click the links printed by the last cell. Tell Claude where you saved them.\n\n"
        "If a step shows a red error, copy the last lines of it to Claude.")
    gpu_hint = "No GPU. Settings -> Accelerator -> GPU T4 x2, then Run All again."
    net_check = code(
        "# 0. Internet must be on (Settings -> Internet -> On)\n"
        "import urllib.request\n"
        "try:\n"
        "    urllib.request.urlopen('https://huggingface.co', timeout=10); print('Internet OK')\n"
        "except Exception as e:\n"
        "    raise SystemExit('No internet. Settings -> Internet -> On (verify your phone in Kaggle), then Run All again. ' + str(e))")
    download = code(
        "# 6. Get the results: right panel -> Output (/kaggle/working), or click the links below\n"
        "import os\n"
        "from IPython.display import FileLink, display\n"
        f"os.chdir('{ROOT}')\n"
        "for f in ['akka_shape.glb', 'akka.glb']:\n"
        "    if os.path.exists(f):\n"
        "        print(f, round(os.path.getsize(f) / 1e6, 1), 'MB'); display(FileLink(f))")
else:
    intro = md(
        "# Akka in 3D (Hunyuan3D-2mv on a free Colab GPU)\n\n"
        "1. **Runtime → Change runtime type → T4 GPU → Save**\n"
        "2. **Runtime → Run all**, then wait about 15–25 minutes (most of it is the one-time download and setup).\n"
        "3. At the end two files download: `akka_shape.glb` (shape only) and `akka.glb` (with colours). "
        "Keep both and tell Claude where you saved them.\n\n"
        "If a step shows a red error, copy the last lines of it to Claude.")
    gpu_hint = "No GPU. Runtime -> Change runtime type -> T4 GPU -> Save, then Run all again."
    net_check = None
    download = code(
        "# 6. Download the results\n"
        "import os\n"
        "from google.colab import files\n"
        f"for f in ['{ROOT}/akka_shape.glb', '{ROOT}/akka.glb']:\n"
        "    if os.path.exists(f):\n"
        "        print(f, round(os.path.getsize(f) / 1e6, 1), 'MB'); files.download(f)")

cells = [intro]
if net_check:
    cells.append(net_check)
cells += [
    code("# 1. Check the GPU\n"
         "import subprocess, sys\n"
         "out = subprocess.run(['nvidia-smi'], capture_output=True, text=True)\n"
         "print(out.stdout or out.stderr)\n"
         f"assert out.returncode == 0, '{gpu_hint}'"),
    code("# 2. Install Hunyuan3D-2 (about 5-10 minutes)\n"
         f"%cd {ROOT}\n"
         "!git clone --depth 1 https://github.com/Tencent/Hunyuan3D-2.git\n"
         f"%cd {ROOT}/Hunyuan3D-2\n"
         "!pip install -q -r requirements.txt\n"
         "!pip install -q -e .\n"
         "# texture tools (compiled for this GPU)\n"
         f"%cd {ROOT}/Hunyuan3D-2/hy3dgen/texgen/custom_rasterizer\n"
         f"!python3 setup.py install > {ROOT}/build_rasterizer.log 2>&1 && echo 'custom_rasterizer OK' || tail -n 30 {ROOT}/build_rasterizer.log\n"
         f"%cd {ROOT}/Hunyuan3D-2/hy3dgen/texgen/differentiable_renderer\n"
         f"!python3 setup.py install > {ROOT}/build_renderer.log 2>&1 && echo 'differentiable_renderer OK' || tail -n 30 {ROOT}/build_renderer.log\n"
         f"%cd {ROOT}/Hunyuan3D-2"),
    code("# 3. Akka's views (cut out from the Gemini sibling sheet; embedded here)\n"
         "import base64, io\n"
         "from PIL import Image\n"
         f"B64 = {json.dumps(imgs)}\n"
         "views = {k: Image.open(io.BytesIO(base64.b64decode(v))).convert('RGBA') for k, v in B64.items()}\n"
         "# side faces image-right = her right side; its mirror stands in for her left side (she is near symmetric)\n"
         "images = {'front': views['front'], 'back': views['back'], 'right': views['side'], 'left': views['side_mirror']}\n"
         "for k, im in images.items():\n"
         f"    im.save(f'{ROOT}/akka_{{k}}.png'); print(k, im.size, im.mode)\n"
         "from IPython.display import display\n"
         "row = Image.new('RGBA', (4 * 256, 256), (235, 235, 235, 255))\n"
         "for i, k in enumerate(['front', 'left', 'back', 'right']):\n"
         "    t = images[k].resize((256, 256)); row.paste(t, (256 * i, 0), t)\n"
         "display(row)"),
    code("# 4. Shape from the 4 views (Hunyuan3D-2mv)\n"
         "import torch, gc\n"
         "from hy3dgen.shapegen import Hunyuan3DDiTFlowMatchingPipeline, FloaterRemover, DegenerateFaceRemover, FaceReducer\n"
         "shape_pipe = Hunyuan3DDiTFlowMatchingPipeline.from_pretrained(\n"
         "    'tencent/Hunyuan3D-2mv', subfolder='hunyuan3d-dit-v2-mv', variant='fp16')\n"
         "try:\n"
         "    shape_pipe.enable_flashvdm(mc_algo='mc')   # faster, lower-memory mesh decoding (as in the repo's gradio_app.py)\n"
         "except Exception as e:\n"
         "    print('flashvdm not used:', e)\n"
         "mesh = shape_pipe(image=images, num_inference_steps=50, octree_resolution=380, num_chunks=20000,\n"
         "                  generator=torch.manual_seed(12345), output_type='trimesh')[0]\n"
         "mesh = FloaterRemover()(mesh)\n"
         "mesh = DegenerateFaceRemover()(mesh)\n"
         "mesh = FaceReducer()(mesh, 40000)\n"
         f"mesh.export('{ROOT}/akka_shape.glb')\n"
         "print('shape done:', len(mesh.faces), 'faces')\n"
         "del shape_pipe; gc.collect(); torch.cuda.empty_cache()"),
    code("# 5. Colours (Hunyuan3D-2 paint). Tries the multi-view texture model first, then the standard one.\n"
         "import trimesh\n"
         "from hy3dgen.texgen import Hunyuan3DPaintPipeline\n"
         f"mesh = trimesh.load('{ROOT}/akka_shape.glb', force='mesh')\n"
         "textured = None\n"
         "for label, kwargs, img in [\n"
         "    ('multi-view (turbo)', {'subfolder': 'hunyuan3d-paint-v2-0-turbo'}, [images['front'], images['left'], images['back']]),\n"
         "    ('front view (standard)', {}, images['front']),\n"
         "]:\n"
         "    try:\n"
         "        paint = Hunyuan3DPaintPipeline.from_pretrained('tencent/Hunyuan3D-2', **kwargs)\n"
         "        try:\n"
         "            paint.enable_model_cpu_offload()   # saves GPU memory on a 16 GB card\n"
         "        except Exception as e:\n"
         "            print('cpu offload not used:', e)\n"
         "        textured = paint(mesh, image=img)\n"
         "        print('texture done with', label)\n"
         "        break\n"
         "    except Exception as e:\n"
         "        print(label, 'failed:', repr(e)[:300])\n"
         "    finally:\n"
         "        paint = None; gc.collect(); torch.cuda.empty_cache()\n"
         "assert textured is not None, 'Both texture runs failed; send Claude the errors above. akka_shape.glb is still usable.'\n"
         f"textured.export('{ROOT}/akka.glb')\n"
         f"print('saved {ROOT}/akka.glb')"),
    download,
]

meta = {"kernelspec": {"name": "python3", "display_name": "Python 3"}}
if not KAGGLE:
    meta.update({"accelerator": "GPU", "colab": {"gpuType": "T4", "name": "akka_3d.ipynb"}})
nb = {"cells": cells, "metadata": meta, "nbformat": 4, "nbformat_minor": 5}
out = HERE / ("akka_3d_kaggle.ipynb" if KAGGLE else "akka_3d.ipynb")
out.write_text(json.dumps(nb, indent=1), encoding="utf-8")
print(out, round(out.stat().st_size / 1e6, 2), "MB")
