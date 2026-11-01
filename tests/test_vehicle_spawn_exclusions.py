"""Hark, 2026-11-01: classes a faction keeps for Eden and Zeus but the mission
never spawns. Every CLASH vehicle pool is built from the one VehicleArrays loop.
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ARRAYS = (ROOT / "13715765820790864929_legacy" / "VehicleArrays.sqf").read_bytes().decode("utf-8")


def test_the_old_btrs_are_listed_and_the_modern_ones_are_not():
    head = ARRAYS[ARRAYS.index("ITW_CLASH_VehicleSpawnExclusions ="):ARRAYS.index("va_pAllVehicles = [];")]
    for name in [
        "rhs_btr60_msv", "rhs_btr70_msv", "rhs_bmp1_msv", "rhs_bmp1d_msv",
        "rhs_bmd1", "rhs_bmd1p", "rhs_bmd1pk",
    ]:
        assert f'"HARK_AFRF_V_{name}"' in head
    assert "btr80" not in head.lower()
    assert "btr82" not in head.lower()
    assert "bmp2" not in head.lower()
    assert "bmd2" not in head.lower()


def test_the_loop_skips_a_listed_class_before_sorting_it():
    check = "if ((toLowerANSI _cfgName) in ITW_CLASH_VehicleSpawnExclusions) exitWith {};"
    assert ARRAYS.count(check) == 1
    assert ARRAYS.index("ITW_CLASH_VehicleSpawnExclusions =") < ARRAYS.index(check)
    assert ARRAYS.index(check) < ARRAYS.index("va_pApcClasses pushBackUnique _cfgName;")
