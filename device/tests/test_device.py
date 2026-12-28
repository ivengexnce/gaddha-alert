"""Unit tests for device stopping-distance math and honest missing-weights refusal."""
from __future__ import annotations

import pathlib
import sys

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from detector import ModelNotLoadedError, PotholeDetector, is_lead_time_sufficient, stopping_distance_m


def test_stopping_distance_matches_readme():
    d30 = stopping_distance_m(30.0)
    d60 = stopping_distance_m(60.0)
    # README.md §5: ~17 m from 30 km/h, ~56 m from 60 km/h (to 20 km/h)
    assert 16.0 <= d30 <= 18.5
    assert 54.0 <= d60 <= 58.0
    assert is_lead_time_sufficient(20.0, 30.0) is True
    assert is_lead_time_sufficient(20.0, 60.0) is False


def test_detector_refuses_fake_predictions_without_weights():
    det = PotholeDetector(model_path=pathlib.Path("missing_model.onnx"))
    assert det.status == "weights_missing"
    with pytest.raises(ModelNotLoadedError):
        det.load()
    with pytest.raises(ModelNotLoadedError):
        det.detect(None)
