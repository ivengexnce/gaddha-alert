"""Convert RDD2022 Pascal VOC XML split manifest into single-class YOLO D40 (pothole).

Reads strictly from data/rdd2022_manifest.json and writes to gitignored
data/rdd2022_d40_yolo/. Never modifies the cached Kaggle download.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import shutil
import xml.etree.ElementTree as ET


def convert_split(manifest_path: pathlib.Path, out_dir: pathlib.Path, target_class: str = "D40") -> dict:
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    root = pathlib.Path(manifest["root"])
    stats: dict[str, dict[str, int]] = {}

    for split_name, rel_images in manifest["splits"].items():
        img_out = out_dir / "images" / split_name
        lbl_out = out_dir / "labels" / split_name
        img_out.mkdir(parents=True, exist_ok=True)
        lbl_out.mkdir(parents=True, exist_ok=True)

        kept_imgs = 0
        kept_boxes = 0
        skipped_boxes = 0

        for rel in rel_images:
            src_img = root / rel
            xml_path = root / "train" / "annotations" / "xmls" / f"{src_img.stem}.xml"
            if not src_img.is_file() or not xml_path.is_file():
                continue

            tr = ET.parse(xml_path).getroot()
            sz = tr.find("size")
            w = float(sz.findtext("width", "0")) if sz is not None else 0.0
            h = float(sz.findtext("height", "0")) if sz is not None else 0.0
            if w <= 0 or h <= 0:
                continue

            lines: list[str] = []
            for obj in tr.findall("object"):
                name = (obj.findtext("name") or "").strip()
                if name != target_class:
                    continue
                bb = obj.find("bndbox")
                if bb is None:
                    skipped_boxes += 1
                    continue
                xmin = max(0.0, min(w, float(bb.findtext("xmin", "0"))))
                ymin = max(0.0, min(h, float(bb.findtext("ymin", "0"))))
                xmax = max(0.0, min(w, float(bb.findtext("xmax", "0"))))
                ymax = max(0.0, min(h, float(bb.findtext("ymax", "0"))))
                bw = xmax - xmin
                bh = ymax - ymin
                if bw <= 1.0 or bh <= 1.0:
                    skipped_boxes += 1
                    continue
                xc = (xmin + xmax) / (2.0 * w)
                yc = (ymin + ymax) / (2.0 * h)
                lines.append(f"0 {xc:.6f} {yc:.6f} {bw / w:.6f} {bh / h:.6f}")
                kept_boxes += 1

            dst_img = img_out / src_img.name
            if not dst_img.exists():
                shutil.copy2(src_img, dst_img)
            (lbl_out / f"{src_img.stem}.txt").write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")
            kept_imgs += 1

        stats[split_name] = {
            "images": kept_imgs,
            "boxes": kept_boxes,
            "skipped_boxes": skipped_boxes,
        }

    data_yaml = (
        f"path: {out_dir.resolve().as_posix()}\n"
        "train: images/train\n"
        "val: images/val\n"
        "test: images/test\n"
        "names:\n"
        "  0: pothole\n"
    )
    (out_dir / "data.yaml").write_text(data_yaml, encoding="utf-8")
    return {
        "target_class": target_class,
        "licence": manifest.get("licence", "CC BY-SA 4.0"),
        "out_dir": str(out_dir),
        "splits": stats,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Convert RDD2022 VOC XML split to single-class YOLO format.")
    parser.add_argument("--manifest", type=pathlib.Path, default=pathlib.Path("data/rdd2022_manifest.json"))
    parser.add_argument("--out-dir", type=pathlib.Path, default=pathlib.Path("data/rdd2022_d40_yolo"))
    parser.add_argument("--target-class", default="D40")
    args = parser.parse_args()
    result = convert_split(args.manifest, args.out_dir, args.target_class)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
