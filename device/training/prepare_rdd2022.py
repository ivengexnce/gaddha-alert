"""Phase 5 dataset preparation & audit script for RDD2022 India D40 (CC BY-SA 4.0).

Downloads/reads strictly outside git (into data/rdd2022/ by default). Never fabricates
metrics or commits raw images/labels.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import random
from collections import Counter

DATASET_ID = "vidishbijalwan/rdd2022-india-pothole-d40"
DATASET_LICENCE = "CC BY-SA 4.0"
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
LABEL_EXTS = {".txt", ".xml", ".json"}


def inspect_and_split(root: pathlib.Path, out_manifest: pathlib.Path, seed: int = 42) -> dict:
    images = sorted(p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in IMAGE_EXTS)
    labels = {p.stem: p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in LABEL_EXTS}
    ext_counts = Counter(p.suffix.lower() for p in images)
    paired = [img for img in images if img.stem in labels]
    unpaired = len(images) - len(paired)

    # Group near-duplicate frame stems (e.g. ind_001_a -> ind_001; India_000123 -> India_000123)
    groups: dict[str, list[pathlib.Path]] = {}
    for img in paired:
        parts = img.stem.replace("-", "_").split("_")
        prefix = "_".join(parts[:2]) if len(parts) >= 3 else img.stem
        groups.setdefault(prefix, []).append(img)

    keys = sorted(groups.keys())
    rng = random.Random(seed)
    rng.shuffle(keys)

    n = len(keys)
    train_end = int(n * 0.7)
    val_end = int(n * 0.85)
    splits: dict[str, list[str]] = {"train": [], "val": [], "test": []}
    for idx, k in enumerate(keys):
        bucket = "train" if idx < train_end else ("val" if idx < val_end else "test")
        for img in groups[k]:
            splits[bucket].append(str(img.relative_to(root)))

    summary = {
        "dataset_id": DATASET_ID,
        "licence": DATASET_LICENCE,
        "root": str(root),
        "total_images": len(images),
        "paired_images": len(paired),
        "unpaired_images": unpaired,
        "image_extensions": dict(ext_counts),
        "split_counts": {k: len(v) for k, v in splits.items()},
        "group_count": len(keys),
        "notes": "Attribution + Share-Alike required if remixed dataset is redistributed.",
        "splits": splits,
    }
    out_manifest.parent.mkdir(parents=True, exist_ok=True)
    out_manifest.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description="Inspect and split RDD2022 India D40 dataset.")
    parser.add_argument("--download", action="store_true", help="Download via kagglehub (requires local network/auth if prompted).")
    parser.add_argument("--dataset-dir", type=pathlib.Path, default=pathlib.Path("data/rdd2022"))
    parser.add_argument("--manifest", type=pathlib.Path, default=pathlib.Path("data/rdd2022_manifest.json"))
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    target = args.dataset_dir
    if args.download:
        import kagglehub  # Lazy import so --dataset-dir works without kagglehub installed

        target = pathlib.Path(kagglehub.dataset_download(DATASET_ID))
        print(f"Downloaded {DATASET_ID} to: {target}")

    if not target.exists():
        raise SystemExit(f"Dataset directory not found: {target}. Pass --download or --dataset-dir.")

    summary = inspect_and_split(target, args.manifest, seed=args.seed)
    print(json.dumps({k: v for k, v in summary.items() if k != "splits"}, indent=2))
    print(f"Manifest written to: {args.manifest}")


if __name__ == "__main__":
    main()
