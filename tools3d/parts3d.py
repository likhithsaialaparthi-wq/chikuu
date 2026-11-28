"""Split a one-piece character GLB into jointed parts so an app can move them (a "rigid rig").

    python parts3d.py <in.glb> <out.glb>

Parts and joints are given in FRONT-VIEW PIXELS (the same units the outline measurements use) and divided by
the model's front height, because hull3d.py saves the model 1 unit tall. Each part becomes its own node whose
origin sits on its joint, so rotating the node swings the part around the joint:

    body (feet at 0)
     ├─ head        (neck)
     │   ├─ earL    (left ear base)
     │   └─ earR    (right ear base)
     ├─ armL        (left shoulder)
     └─ armR        (right shoulder)

X > 0 is the character's left (image right in the front view), Y is up, Z faces the viewer.
"""
import argparse
import numpy as np
import trimesh

FRONT_H = 919.0  # Surya's front-view height in pixels (ears to feet)

JOINTS = {   # pixels → divided by FRONT_H below
    "head": (0, 440, 0),
    "earL": (92, 705, 0),
    "earR": (-92, 705, 0),
    "armL": (150, 395, 0),
    "armR": (-150, 395, 0),
}
PARENT = {"head": "body", "earL": "head", "earR": "head", "armL": "body", "armR": "body"}


def classify(c):
    """Part name for each triangle centre c (N×3, in front pixels)."""
    X, Y = c[:, 0], c[:, 1]
    part = np.full(len(c), "body", dtype=object)
    head = Y > 440
    part[head] = "head"
    ear = (Y > 770) | ((Y > 705) & (np.abs(X) > 58))
    part[ear & (X >= 0)] = "earL"
    part[ear & (X < 0)] = "earR"
    arm = (np.abs(X) > 168) & (Y > 200) & (Y < 440)   # cut a little outside the shoulder joint (150) so the joint stays round
    part[arm & (X > 0)] = "armL"
    part[arm & (X < 0)] = "armR"
    return part


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inp")
    ap.add_argument("out")
    args = ap.parse_args()

    loaded = trimesh.load(args.inp)
    mesh = loaded if isinstance(loaded, trimesh.Trimesh) else list(loaded.geometry.values())[0]
    centres_px = mesh.triangles_center * FRONT_H
    parts = classify(centres_px)

    pivots = {k: np.array(v, float) / FRONT_H for k, v in JOINTS.items()}
    pivots["body"] = np.zeros(3)
    scene = trimesh.Scene()
    order = ["body", "head", "earL", "earR", "armL", "armR"]
    for name in order:
        idx = np.nonzero(parts == name)[0]
        if len(idx) == 0:
            print(f"  {name}: no triangles (check the rules)")
            continue
        sub = mesh.submesh([idx], append=True)
        sub.apply_translation(-pivots[name])            # part origin = its joint
        try:
            sub.visual.material.doubleSided = True      # the cut edges never show a see-through hole
        except AttributeError:
            pass
        parent = PARENT.get(name)
        local = pivots[name] - (pivots[parent] if parent else 0)
        T = trimesh.transformations.translation_matrix(local)
        scene.add_geometry(sub, node_name=name, geom_name=name,
                           parent_node_name=parent if parent else None, transform=T)
        print(f"  {name:5s}: {len(idx):6d} triangles, joint at {np.round(pivots[name], 3)}")
    scene.export(args.out, include_normals=True)
    print(f"saved {args.out}")


if __name__ == "__main__":
    main()
