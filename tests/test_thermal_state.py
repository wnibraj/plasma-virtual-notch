from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from control_bridge import hardware_thermal_state


def test_missing_thermal_data(tmp_path):
    assert hardware_thermal_state(tmp_path) == {"high": None, "critical": None, "gpu_suspended": False}


def test_hardware_limits_and_ambiguous_gpu(tmp_path):
    sensor = tmp_path / "class/hwmon/hwmon3"
    sensor.mkdir(parents=True)
    for name, value in {"name": "coretemp", "temp1_label": "Package id 0",
                        "temp1_max": "90000", "temp1_crit": "101000"}.items():
        (sensor / name).write_text(value)
    drm = tmp_path / "class/drm"
    power = drm / "card1/device/power"
    power.mkdir(parents=True)
    (power / "runtime_status").write_text("suspended")
    (drm / "card1-eDP-1").mkdir()
    assert hardware_thermal_state(tmp_path) == {"high": 90, "critical": 101, "gpu_suspended": True}
    (drm / "card2").mkdir()
    assert not hardware_thermal_state(tmp_path)["gpu_suspended"]


def test_multiple_hwmon_min_limits_and_invalid_values(tmp_path):
    for name, max_val, crit_val in (("hwmon0", "95000", "105000"), ("hwmon1", "90000", "invalid")):
        d = tmp_path / f"class/hwmon/{name}"
        d.mkdir(parents=True)
        (d / "name").write_text("coretemp\n")
        (d / "temp1_label").write_text("Package id 0\n")
        (d / "temp1_max").write_text(max_val + "\n")
        (d / "temp1_crit").write_text(crit_val + "\n")

    assert hardware_thermal_state(tmp_path) == {
        "high": 90.0,
        "critical": 105.0,
        "gpu_suspended": False,
    }
