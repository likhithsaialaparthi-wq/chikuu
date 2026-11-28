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

FRONT_H = 919.0      # Surya's reference front-view height in pixels (ears to feet); every pixel number below is
FRONT_H_TOL = 0.03   # in this reference scale and is scaled by (measured front height / FRONT_H)

JOINTS = {   # reference pixels; surya3d.py replaces the arm and ear joints with measured ones
    "head": (0, 440, 0),          # neck: centre of the cut at the bottom of the head
    "earL": (86, 752, -48),       # ear base on top of the head (the ears sit behind the face)
    "earR": (-86, 752, -48),
    "armL": (150, 362, -4),       # shoulder: centre of the round arm where it enters the body
    "armR": (-150, 362, -4),
}
PARENT = {"head": "body", "earL": "head", "earR": "head", "armL": "body", "armR": "body"}
CUT = {               # reference pixels
    "head_y": 440,    # neck cut plane
    "ear_y": 752,     # ears start where the dome of the head ends
    "ear_x": 40,      # |X| beyond this above ear_y is ear (the tuft in the middle stays head)
    "arm_y": (190, 440),
}
ARM_AXIS = (0.8, -0.6)  # left arm direction (X, Y) in the A-pose, shoulder -> paw; the right arm is mirrored


def check_front_height(front_h):
    """The pixel thresholds are tuned for Surya's front view; refuse a front view that is not the same scale."""
    if abs(front_h / FRONT_H - 1) > FRONT_H_TOL:
        raise ValueError(f"front view is {front_h:.0f} px tall but the part rules are tuned for {FRONT_H:.0f} px "
                         f"(allowed {FRONT_H_TOL:.0%}): re-crop the views or retune JOINTS/CUT in parts3d.py")
    return front_h / FRONT_H


def scaled_joints(front_h):
    k = front_h / FRONT_H
    return {n: np.array(v, float) * k for n, v in JOINTS.items()}


def classify(c, front_h=FRONT_H, joints=None, arm_axis=None):
    """Part name for each triangle centre c (N×3, in front pixels).

    Arms are cut by the plane through the shoulder joint perpendicular to the arm, so the arm's open end is a
    circle around the joint (hidden by the shoulder ball). joints / arm_axis: measured values (front pixels)."""
    k = front_h / FRONT_H
    joints = joints or scaled_joints(front_h)
    ax = np.asarray(arm_axis if arm_axis is not None else ARM_AXIS, float)
    X, Y = c[:, 0], c[:, 1]
    part = np.full(len(c), "body", dtype=object)
    part[Y > CUT["head_y"] * k] = "head"
    ear = (Y > CUT["ear_y"] * k) & (np.abs(X) > CUT["ear_x"] * k)
    part[ear & (X >= 0)] = "earL"
    part[ear & (X < 0)] = "earR"
    for name, side in (("armL", 1), ("armR", -1)):
        j = joints[name]
        along = (X - j[0]) * ax[0] * side + (Y - j[1]) * ax[1]
        arm = (side * X > side * j[0]) & (along > 0) & (Y > CUT["arm_y"][0] * k) & (Y < CUT["arm_y"][1] * k)
        part[arm] = name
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
