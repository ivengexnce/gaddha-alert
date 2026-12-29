"""Train a single-class pothole detector (RDD2022 India D40) and export ONNX.

LICENCE NOTICE:
  - Dataset `vidishbijalwan/rdd2022-india-pothole-d40`: CC BY-SA 4.0
  - Ultralytics YOLO (`yolo11n.pt` / `yolov8n.pt`): AGPL-3.0
    (Commercial closed-source deployment requires open-sourcing or an Enterprise licence;
     for Apache-2.0 alternatives see `ai/training/train_apache2.md`.)

Outputs (all gitignored):
  - Weights & logs under `models/runs/`
  - Best exported ONNX at `models/pothole_detector.onnx`
  - Measured validation & test metrics at `models/metrics.json`
"""
from __future__ import annotations

import argparse
import json
import pathlib
import shutil
import time


def main() -> None:
    parser = argparse.ArgumentParser(description="Train pothole detector on prepared RDD2022 D40 YOLO dataset.")
    parser.add_argument("--data", type=pathlib.Path, default=pathlib.Path("data/rdd2022_d40_yolo/data.yaml"))
    parser.add_argument("--model", default="yolo11n.pt", help="Lightweight pretrained checkpoint (e.g. yolo11n.pt or yolov8n.pt)")
    parser.add_argument("--epochs", type=int, default=30)
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--out-dir", type=pathlib.Path, default=pathlib.Path("models"))
    args = parser.parse_args()

    if not args.data.is_file():
        raise SystemExit(
            f"Dataset YAML not found: {args.data}. Run prepare_rdd2022.py and voc_to_yolo.py first."
        )

    import torch
    from ultralytics import YOLO

    device = 0 if torch.cuda.is_available() else "cpu"
    print(f"[LICENCE] Ultralytics YOLO is AGPL-3.0 | Dataset RDD2022 D40 is CC BY-SA 4.0")
    print(f"[HW] device={device} cuda={torch.cuda.is_available()} "
          f"gpu={torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'none'}")

    args.out_dir.mkdir(parents=True, exist_ok=True)
    t0 = time.time()

    model = YOLO(args.model)
    model.train(
        data=str(args.data.resolve()),
        epochs=args.epochs,
        imgsz=args.imgsz,
        batch=args.batch,
        workers=args.workers,
        device=device,
        project=str((args.out_dir / "runs").resolve()),
        name="pothole_d40",
        exist_ok=True,
        amp=torch.cuda.is_available(),
        patience=10,
        plots=True,
    )

    best_pt = args.out_dir / "runs" / "pothole_d40" / "weights" / "best.pt"
    if not best_pt.is_file():
        raise SystemExit(f"Training completed without best.pt at {best_pt}")

    trained = YOLO(str(best_pt))
    val_metrics = trained.val(data=str(args.data.resolve()), split="val", imgsz=args.imgsz, device=device)
    test_metrics = trained.val(data=str(args.data.resolve()), split="test", imgsz=args.imgsz, device=device)

    exported_onnx = pathlib.Path(trained.export(format="onnx", imgsz=args.imgsz, opset=12, simplify=False))
    target_onnx = args.out_dir / "pothole_detector.onnx"
    shutil.copy2(exported_onnx, target_onnx)

    elapsed_s = round(time.time() - t0, 1)
    summary = {
        "model_base": args.model,
        "model_licence": "AGPL-3.0 (Ultralytics)",
        "dataset": "vidishbijalwan/rdd2022-india-pothole-d40",
        "dataset_licence": "CC BY-SA 4.0",
        "epochs": args.epochs,
        "imgsz": args.imgsz,
        "batch": args.batch,
        "device": str(device),
        "elapsed_seconds": elapsed_s,
        "best_pt": str(best_pt),
        "exported_onnx": str(target_onnx),
        "val": {
            "precision": round(float(val_metrics.box.mp), 4),
            "recall": round(float(val_metrics.box.mr), 4),
            "map50": round(float(val_metrics.box.map50), 4),
            "map50_95": round(float(val_metrics.box.map), 4),
        },
        "test": {
            "precision": round(float(test_metrics.box.mp), 4),
            "recall": round(float(test_metrics.box.mr), 4),
            "map50": round(float(test_metrics.box.map50), 4),
            "map50_95": round(float(test_metrics.box.map), 4),
        },
    }
    metrics_path = args.out_dir / "metrics.json"
    metrics_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))
    print(f"[DONE] Metrics written to {metrics_path}")


if __name__ == "__main__":
    main()
