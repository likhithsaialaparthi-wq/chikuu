"""Builds tools3d/colab/akka_3d.ipynb: a Google Colab notebook (free T4 GPU) that turns Akka's Gemini views into a
textured 3D model with Tencent Hunyuan3D-2mv (multi-view shape) + Hunyuan3D-2 paint (texture), then downloads it.

The four views are embedded in the notebook (base64), so the user only uploads the .ipynb and presses Run all.
API calls follow the official repo's examples (examples/shape_gen_multiview.py, examples/textured_shape_gen_multiview.py,
examples/fast_texture_gen_multiview.py, gradio_app.py) as read on 28 Nov 2026.

Run:  python tools3d/colab/make_akka_notebook.py <folder with front.png back.png side.png side_mirror.png>
"""
import base64
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
src = pathlib.Path(sys.argv[1])
imgs = {k: base64.b64encode((src / f"{k}.png").read_bytes()).decode() for k in ["front", "back", "side", "side_mirror"]}


def md(text):
    return {"cell_type": "markdown", "metadata": {}, "source": text}


def code(text):
    return {"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [], "source": text}


cells = [
    md("# Akka in 3D (Hunyuan3D-2mv on a free Colab GPU)\n\n"
       "1. **Runtime → Change runtime type → T4 GPU → Save**\n"
       "2. **Runtime → Run all**, then wait about 15–25 minutes (most of it is the one-time download and setup).\n"
       "3. At the end two files download: `akka_shape.glb` (shape only) and `akka.glb` (with colours). "
       "Keep both and tell Claude where you saved them.\n\n"
       "If a step shows a red error, copy the last lines of it to Claude."),
    code("# 1. Check the GPU\n"
         "import subprocess, sys\n"
         "out = subprocess.run(['nvidia-smi'], capture_output=True, text=True)\n"
         "print(out.stdout or out.stderr)\n"
         "assert out.returncode == 0, 'No GPU. Runtime -> Change runtime type -> T4 GPU -> Save, then Run all again.'"),
    code("# 2. Install Hunyuan3D-2 (about 5-10 minutes)\n"
         "%cd /content\n"
         "!git clone --depth 1 https://github.com/Tencent/Hunyuan3D-2.git\n"
         "%cd /content/Hunyuan3D-2\n"
         "!pip install -q -r requirements.txt\n"
         "!pip install -q -e .\n"
         "# texture tools (compiled for this GPU)\n"
         "%cd /content/Hunyuan3D-2/hy3dgen/texgen/custom_rasterizer\n"
         "!python3 setup.py install > /content/build_rasterizer.log 2>&1 && echo 'custom_rasterizer OK' || tail -n 30 /content/build_rasterizer.log\n"
         "%cd /content/Hunyuan3D-2/hy3dgen/texgen/differentiable_renderer\n"
         "!python3 setup.py install > /content/build_renderer.log 2>&1 && echo 'differentiable_renderer OK' || tail -n 30 /content/build_renderer.log\n"
         "%cd /content/Hunyuan3D-2"),
    code("# 3. Akka's views (cut out from the Gemini sibling sheet; embedded here)\n"
         "import base64, io\n"
         "from PIL import Image\n"
         f"B64 = {json.dumps(imgs)}\n"
         "views = {k: Image.open(io.BytesIO(base64.b64decode(v))).convert('RGBA') for k, v in B64.items()}\n"
         "# side.png faces image-right = her right side; its mirror stands in for her left side (she is near symmetric)\n"
         "images = {'front': views['front'], 'back': views['back'], 'right': views['side'], 'left': views['side_mirror']}\n"
         "for k, im in images.items():\n"
         "    im.save(f'/content/akka_{k}.png'); print(k, im.size, im.mode)\n"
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
         "mesh.export('/content/akka_shape.glb')\n"
         "print('shape done:', len(mesh.faces), 'faces')\n"
         "del shape_pipe; gc.collect(); torch.cuda.empty_cache()"),
    code("# 5. Colours (Hunyuan3D-2 paint). Tries the multi-view texture model first, then the standard one.\n"
         "import trimesh\n"
         "from hy3dgen.texgen import Hunyuan3DPaintPipeline\n"
         "mesh = trimesh.load('/content/akka_shape.glb', force='mesh')\n"
         "textured = None\n"
         "for label, kwargs, img in [\n"
         "    ('multi-view (turbo)', {'subfolder': 'hunyuan3d-paint-v2-0-turbo'}, [images['front'], images['left'], images['back']]),\n"
         "    ('front view (standard)', {}, images['front']),\n"
         "]:\n"
         "    try:\n"
         "        paint = Hunyuan3DPaintPipeline.from_pretrained('tencent/Hunyuan3D-2', **kwargs)\n"
         "        try:\n"
         "            paint.enable_model_cpu_offload()   # saves GPU memory on a 16 GB T4\n"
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
         "textured.export('/content/akka.glb')\n"
         "print('saved /content/akka.glb')"),
    code("# 6. Download the results\n"
         "import os\n"
         "from google.colab import files\n"
         "for f in ['/content/akka_shape.glb', '/content/akka.glb']:\n"
         "    if os.path.exists(f):\n"
         "        print(f, round(os.path.getsize(f) / 1e6, 1), 'MB'); files.download(f)"),
]

nb = {"cells": cells, "metadata": {"accelerator": "GPU", "colab": {"gpuType": "T4", "name": "akka_3d.ipynb"},
                                    "kernelspec": {"name": "python3", "display_name": "Python 3"}},
      "nbformat": 4, "nbformat_minor": 5}
out = HERE / "akka_3d.ipynb"
out.write_text(json.dumps(nb, indent=1), encoding="utf-8")
print(out, round(out.stat().st_size / 1e6, 2), "MB")
