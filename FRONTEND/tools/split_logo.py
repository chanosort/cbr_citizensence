"""One-time script to split assets/images/app_logo.png into 3 transparent PNG
layers of identical dimensions:
  - logo_c.png      (blue C arc)
  - logo_people.png (3 people figures inside the C opening)
  - logo_leaf.png   (green leaf)

Also verifies that compositing the 3 layers over #0A3A8C matches the original.
"""

from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets" / "images" / "app_logo.png"
OUT_DIR = ROOT / "assets" / "images" / "logo_layers"


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    im = Image.open(SRC).convert("RGBA")
    arr = np.array(im, dtype=np.uint8)
    h, w, _ = arr.shape

    r = arr[:, :, 0].astype(np.float32)
    g = arr[:, :, 1].astype(np.float32)
    b = arr[:, :, 2].astype(np.float32)
    a = arr[:, :, 3].astype(np.float32)

    # 1. Soft green-leaf mask: green channel dominates both red and blue.
    green_score = np.minimum(g - r, g - b)
    # Soft ramp from 0..15 so anti-aliased edges blend smoothly.
    leaf_weight = np.clip(green_score / 15.0, 0.0, 1.0)
    # Restrict leaf to the lower-right/bottom region where the leaf lives.
    yy, xx = np.mgrid[0:h, 0:w]
    leaf_region = (yy >= 540) & (xx >= 170)
    leaf_weight = np.where(leaf_region, leaf_weight, 0.0)

    # 2. Separate C arc from the 3 people using connected components on non-leaf pixels.
    non_leaf_opaque = (a > 12) & (leaf_weight < 0.5)
    comp_id = np.zeros((h, w), dtype=np.int32)
    cid = 0
    comp_sizes: list[tuple[int, int]] = []

    for y in range(h):
        for x in range(w):
            if non_leaf_opaque[y, x] and comp_id[y, x] == 0:
                cid += 1
                q = deque([(y, x)])
                comp_id[y, x] = cid
                count = 0
                while q:
                    cy, cx = q.popleft()
                    count += 1
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < h and 0 <= nx < w:
                            if non_leaf_opaque[ny, nx] and comp_id[ny, nx] == 0:
                                comp_id[ny, nx] = cid
                                q.append((ny, nx))
                comp_sizes.append((count, cid))

    comp_sizes.sort(reverse=True)
    # Largest connected component is the C arc; remaining significant components
    # inside the C opening are the 3 people (heads + torsos).
    c_cid = comp_sizes[0][1]
    people_mask = (comp_id > 0) & (comp_id != c_cid)

    # Dilate people_mask by 2px so anti-aliased fringe pixels around the 3 people
    # go cleanly to logo_people.png instead of logo_c.png.
    people_dilated = people_mask.copy()
    for _ in range(2):
        p = people_dilated
        people_dilated = (
            p
            | np.roll(p, 1, axis=0)
            | np.roll(p, -1, axis=0)
            | np.roll(p, 1, axis=1)
            | np.roll(p, -1, axis=1)
        )
    # Keep people strictly inside the C opening bounding box so C arc edges aren't touched.
    people_region = (xx >= 250) & (xx <= 800) & (yy >= 340) & (yy <= 710)
    people_dilated &= people_region

    # Compute per-layer alpha weights summing to 1.0 of original alpha.
    rem_weight = 1.0 - leaf_weight
    people_weight = np.where(people_dilated, rem_weight, 0.0)
    c_weight = np.clip(rem_weight - people_weight, 0.0, 1.0)

    def save_layer(name: str, weight: np.ndarray) -> Image.Image:
        out = arr.copy()
        out[:, :, 3] = np.clip(np.round(a * weight), 0, 255).astype(np.uint8)
        layer = Image.fromarray(out, mode="RGBA")
        layer.save(OUT_DIR / name)
        return layer

    layer_c = save_layer("logo_c.png", c_weight)
    layer_people = save_layer("logo_people.png", people_weight)
    layer_leaf = save_layer("logo_leaf.png", leaf_weight)

    # 3. Verify by compositing all 3 layers over #0A3A8C and comparing to original.
    bg = Image.new("RGBA", (w, h), (10, 58, 140, 255))
    orig_comp = Image.alpha_composite(bg, im)
    rebuilt = Image.alpha_composite(bg, layer_c)
    rebuilt = Image.alpha_composite(rebuilt, layer_people)
    rebuilt = Image.alpha_composite(rebuilt, layer_leaf)

    diff = np.abs(
        np.array(orig_comp, dtype=np.int16) - np.array(rebuilt, dtype=np.int16)
    )
    print(
        f"Split complete: {w}x{h} -> {OUT_DIR}\n"
        f"  C pixels:      {(c_weight > 0.1).sum()}\n"
        f"  People pixels: {(people_weight > 0.1).sum()}\n"
        f"  Leaf pixels:   {(leaf_weight > 0.1).sum()}\n"
        f"  Max channel diff vs original over #0A3A8C: {diff.max()}\n"
        f"  Mean channel diff: {diff.mean():.4f}"
    )


if __name__ == "__main__":
    main()
