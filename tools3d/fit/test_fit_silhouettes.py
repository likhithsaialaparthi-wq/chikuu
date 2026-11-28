"""Checks for the silhouette renderer and fitter.   python -m pytest tools3d/fit -q"""
import copy
import json
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fit_silhouettes as F  # noqa: E402

PIX = 0.002
US = np.arange(-0.5, 0.5, PIX) + PIX / 2
YS = np.arange(1.0, 0.0, -PIX) - PIX / 2


def render(parts, az, exclude=()):
    return F.coverage(F.project_shapes(F.shapes_3d(parts), az, exclude), US, YS, PIX) >= 0.5


def u_centre(mask):
    return US[np.nonzero(mask.any(0))[0]].mean()


def width(mask):
    cols = np.nonzero(mask.any(0))[0]
    return (cols.max() - cols.min() + 1) * PIX


def test_sphere_area_and_view_directions():
    parts = {"s": {"type": "sphere", "centre": [0.1, 0.5, 0.2], "radius": 0.05}}
    m = render(parts, 0)
    assert abs(m.sum() * PIX * PIX / (math.pi * 0.05 ** 2) - 1) < 0.02
    assert abs(u_centre(m) - 0.1) < PIX            # front: x>0 is image right
    assert abs(u_centre(render(parts, 180)) + 0.1) < PIX   # back: image horizontal is -x
    assert abs(u_centre(render(parts, 90)) - 0.2) < PIX    # side: image horizontal is +z
    assert abs(u_centre(render(parts, 45)) - 0.3 / math.sqrt(2)) < PIX


def test_flattened_capsule_and_torus_widths():
    ear = {"e": {"type": "capsule", "a": [0, 0.3, 0], "b": [0, 0.6, 0], "r": 0.04, "flatten": 0.5}}
    assert abs(width(render(ear, 0)) - 0.08) < 2 * PIX
    assert abs(width(render(ear, 90)) - 0.04) < 2 * PIX
    ring = {"t": {"type": "torus", "centre": [0, 0.5, 0], "major": 0.12, "minor": 0.02}}
    for az in (0, 45, 90):
        m = render(ring, az)
        assert abs(width(m) - 0.28) < 2 * PIX
        assert abs(np.nonzero(m.any(1))[0].size * PIX - 0.04) < 2 * PIX


def test_side_view_drops_excluded_parts():
    parts = {"armL": {"type": "capsule", "a": [0.1, 0.4, 0], "b": [0.3, 0.3, 0], "r": 0.03}}
    assert render(parts, 90).any()
    assert not render(parts, 90, exclude={"armL"}).any()


def test_fit_slots_follow_the_fit_list():
    model = json.loads(F.PARAMS_IN.read_text(encoding="utf-8"))
    slots = F.fit_slots(model)
    names = {(p, f) for p, f, _, _ in slots}
    assert ("legL", "r") in names and ("tail", "radius") in names and ("scarf", "major") in names
    assert ("scarf", "minor") not in names and ("eyeL", "centre") not in names
    parts = copy.deepcopy(model["parts"])
    v = F.get_vec(parts, slots)
    F.set_vec(parts, slots, v + 0.01)
    assert np.allclose(F.get_vec(parts, slots), v + 0.01)


def test_regulariser_rewards_symmetry_and_attachment():
    model = json.loads(F.PARAMS_IN.read_text(encoding="utf-8"))
    reg = F.Regulariser(model["parts"])
    base = reg.terms(model["parts"])
    parts = copy.deepcopy(model["parts"])
    parts["earL"]["a"][1] += 0.1                     # ear base lifted off the head, and no longer mirrors earR
    moved = reg.terms(parts)
    assert moved["attach"] > base["attach"] + 1e-3
    assert moved["sym"] > base["sym"]
    parts = copy.deepcopy(model["parts"])
    parts["head"]["radii"][2] *= 0.8                 # eyes would float in front of a shallower head
    assert reg.terms(parts)["face"] > 1e-3
    parts = copy.deepcopy(model["parts"])
    parts["tail"]["centre"][0] += 0.02               # the tail leaves the midline
    assert reg.terms(parts)["sym"] > base["sym"] + 1e-3


def test_written_json_keeps_the_schema():
    model = json.loads(F.PARAMS_IN.read_text(encoding="utf-8"))
    slots = F.fit_slots(model)
    fitted = F.fitted_model(model, slots, F.get_vec(model["parts"], slots) + 0.005)
    back = json.loads(F.dump_like(fitted))

    def shape(x):
        if isinstance(x, dict):
            return {k: shape(v) for k, v in x.items()}
        if isinstance(x, list):
            return [shape(v) for v in x]
        return type(x).__name__ if not isinstance(x, (int, float)) or isinstance(x, bool) else "num"

    assert shape(back) == shape(model)
    assert list(back) == list(model) and list(back["parts"]) == list(model["parts"])
    assert back["parts"]["armL"]["joint"][0] == round(model["parts"]["armL"]["joint"][0] + 0.005, 4)
    # the neck joint follows the scarf height, not the (also moved) head radius
    assert back["parts"]["head"]["joint"][1] == round(model["parts"]["head"]["joint"][1] + 0.005, 4)
