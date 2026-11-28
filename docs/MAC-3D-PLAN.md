# Surya in real 3D: Mac plan (Mac → Android app)

*28 Nov 2026. Sources checked today are listed at the end. "Community" = not made by the original lab; works, but experimental.*

## Verdict
**Yes, it can be done**, with three honest limits:
1. **The Mac needs an Apple Silicon chip (M1–M4) and ideally 24 GB+ memory.** With 16 GB, only the lighter Stable Fast 3D route is realistic.
2. **The Mac tools take one image only** (our front A-pose). The back and sides are guessed by the AI. Our other three views can't be fed in on the Mac. (Only the cloud TRELLIS demo takes all four.)
3. **Moving arms and a talking face are extra work in Blender**, and **3D inside a Flutter Android app uses young (pre-1.0) packages**. For the Sunday submission, 3D Surya is a **stretch goal**. The 2.5D puppet that already works stays the safe demo.

## Your Mac: M4, 16 GB (decided 28 Nov)
| Job | On this Mac? | Why |
|---|---|---|
| trellis-mac / Hunyuan3D-2.1-mac (best Mac quality) | **No** | They want 24 GB+; trellis-mac peaks ~18 GB, so 16 GB means heavy swapping or a crash |
| **Stable Fast 3D** (single image, textured GLB) | **Yes, as the Mac option** | Official experimental Mac support; its README recommends CPU mode below 32 GB (`SF3D_USE_CPU=1`). Lower quality than TRELLIS; back of Surya is guessed |
| **Generation with all 4 views** | **Use the cloud TRELLIS script instead** (`tools3d/make_3d.py` + a free Hugging Face token) | Best quality we can get today; runs on Hugging Face GPUs, not on the Mac |
| **Blender cleanup, parts, pivots, face, export** | **Yes, the Mac's main job** | Blender runs natively on Apple Silicon; 16 GB is enough for a ≤20K-triangle character |

**Plan for today:** generate with cloud TRELLIS (4 views) and, in parallel, try Stable Fast 3D on the Mac as a backup. Keep the better model. Do Step 2 (Blender) on the Mac.

Stable Fast 3D on the Mac (check the exact steps in its README before running):
```
git clone https://github.com/Stability-AI/stable-fast-3d.git
cd stable-fast-3d
# create a Python environment and install as the README's macOS section says
export PYTORCH_ENABLE_MPS_FALLBACK=1
export SF3D_USE_CPU=1
python run.py surya_1_front_cutout.png --texture-resolution 1024
```
(The model is gated on Hugging Face: accept its licence on its page, then log in with a token.)

## The pipeline
```
Gemini front A-pose ──▶ Mac: image→3D (textured GLB, ~5–15 min) ──▶ Mac: Blender
   (have it)              trellis-mac or Hunyuan3D-2.1-mac            clean, shrink to ≤20K triangles,
                          (fallback: Stable Fast 3D)                   split into parts, pivots, expressions
                                                                           │ export GLB (≤5 MB, 1024 px texture)
                                                                           ▼
                                                     Copy GLB back → chikuu/art/surya/3d/surya_app.glb
                                                                           ▼
                                           Android (Flutter): 3D view plays emotions from the phone's cues
```

## Step 1 — Generate on the Mac (today)
Pick by memory (Apple menu → About This Mac):

| Mac memory | Tool | Output | Time (reported) | Disk |
|---|---|---|---|---|
| **24 GB+** | **trellis-mac** (community port of Microsoft TRELLIS.2) | Textured PBR GLB | ~5 min on M4 Pro (can throttle to ~30 min) | ~15 GB weights |
| **24 GB+** (alternative) | **Hunyuan3D-2.1-mac** (community fork of Tencent 2.1) | Textured GLB (low-res texture on Mac) | ~14 min on M4 Pro 24 GB | ~30 GB |
| **16 GB** | **Stable Fast 3D** (Stability AI, official experimental Mac support) | Textured GLB | not stated; use CPU mode under 32 GB | a few GB |

**trellis-mac** commands (from its README; run in Terminal on the Mac):
```
git clone https://github.com/shivampkumar/trellis-mac.git
cd trellis-mac
xcodebuild -downloadComponent MetalToolchain
hf auth login
bash setup.sh
source .venv/bin/activate
python generate.py surya_1_front.png
```
(`hf auth login` needs a free Hugging Face token; some model weights are gated and need a click-through on their Hugging Face page.)

**Input image:** use our `surya_1_front.png`. Remove the grey background first (I'll make a transparent PNG), so the Mac tool doesn't need its own background remover. That matters because trellis-mac's default remover (RMBG-2.0) is **non-commercial**.

**Run a second seed** if the first model has holes or a lumpy back; keep the best.

## Step 2 — Clean and prepare in Blender (Mac, free, Apple Silicon native)
1. Import the GLB. Delete stray bits; fill small holes.
2. **Shrink for phones:** Decimate to **≤ 20,000 triangles**; texture **1024 × 1024**; one material.
3. **Make it move (simplest robust way, like our 2D puppet):** split the mesh into parts: **body, head, left arm, right arm, left ear, right ear** (+ tail). Set each part's pivot at its joint (shoulder, neck, ear base). The app then rotates parts directly. No skin weights to paint. (A full skeleton with Rigify is possible later; Mixamo/Meshy auto-rig are humanoid-only and may fail on a plush.)
4. **Face:**
   - Option A (fast): keep the face in the texture, and add a small separate **mouth** mesh and **eyelid** meshes the app opens/closes.
   - Option B: shape keys (morph targets) for "mouth open", "smile", "blink". glTF export supports shape keys.
5. Face Surya toward **+Z**, feet at the origin, real-world scale ~1 unit tall.
6. **Export glTF Binary (.glb)** with "Animation", "Shape keys", "Skinning" on. Target **≤ 5 MB**.
7. Copy it back (AirDrop/USB/Drive) into `Downloads\chikuu-3d\model\surya_app.glb` on the Windows laptop, or straight into the repo.

## Step 3 — Show it in the Android app
| Option | What it is | Fit |
|---|---|---|
| **flutter_scene** | Pure Dart 3D (Flutter GPU / Impeller); skinning, morph targets, per-clip control | Best fit for our Flutter apps; **pre-1.0**, needs recent Flutter with Impeller; Android TV untested |
| **thermion_flutter** | Google Filament inside Flutter | Mature engine; **pre-1.0 wrapper; arm64 Android only** (old 32-bit phones won't run it) |
| **SceneView (native Android)** | Filament-based native view; stable on Android; Android TV in alpha | Most mature; needs a platform view + a small Kotlin bridge |
| model_viewer_plus | WebView + Google's model-viewer | Easiest, but heavy on weak devices; avoid for the TV |

**Plan:** spike `flutter_scene` with the GLB first (≈2 h). If it struggles on a cheap phone or the TV, switch to SceneView.

**Phone budget (unknown devices):** ≤ 20K triangles, one 1024 px texture, ≤ 5 MB GLB, 30 fps target, no real-time shadows (use a soft blob shadow image), one light + environment. Google's own AR guidance allows up to 100K triangles / 2048 px / 10 MB, but that's for capable phones.

**Same commands as today:** the 3D view listens to the same cue packets (`face`, `react`, `say`), so the phone app doesn't change. Only the TV's renderer swaps from the 2.5D puppet to the 3D model.

## Time estimate
| Step | Time |
|---|---|
| Mac install + model download | 30–60 min (mostly download) |
| Generation (+ a second try) | 10–30 min |
| Blender cleanup, parts, pivots, simple face | 1–2 h (someone comfortable in Blender; I can write a Blender Python script for the shrink/split/export steps) |
| Flutter 3D spike on Android | 2–4 h, with risk |
| **Total** | **~half a day**, so realistic only if the 2.5D demo is already safe |

## Licences to keep in mind
- **TRELLIS.2 / trellis-mac code: MIT.** Its background remover RMBG-2.0 is non-commercial, so we pre-cut the image ourselves.
- **Hunyuan3D-2.1:** not allowed in the EU, UK or South Korea; a separate licence is needed above 1M monthly users. Fine for India.
- **Stable Fast 3D:** free commercial use up to US$1M yearly revenue.

## What I need from you
1. Your Mac's **chip and memory**.
2. Who runs the commands on the Mac: **you** (I give exact steps), or set up **SSH (Remote Login)** so I can run them from here.

## Sources (28 Nov 2026)
trellis-mac: github.com/shivampkumar/trellis-mac · TRELLIS.2: github.com/microsoft/TRELLIS.2 · Hunyuan3D-2.1-mac: github.com/VladimirTalyzin/hunyuan3d-2.1-mac · Hunyuan3D-2.1 licence: github.com/Tencent-Hunyuan/Hunyuan3D-2.1 · Stable Fast 3D: github.com/Stability-AI/stable-fast-3d · Blender requirements: blender.org/download/requirements · glTF exporter: github.com/KhronosGroup/glTF-Blender-IO · flutter_scene: github.com/bdero/flutter_scene · thermion: pub.dev/packages/thermion_flutter · SceneView: github.com/SceneView/sceneview-android · Scene Viewer budgets: developers.google.com/ar/develop/scene-viewer
