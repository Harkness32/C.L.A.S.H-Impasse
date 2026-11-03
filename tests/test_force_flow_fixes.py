"""Hark's 2026-11-01 JTF vs AFRF run: Russia fielded mostly AA, bought a truck
every few minutes, and no drop or bite-back ever launched.
"""

import re
from pathlib import Path

MISSION = Path(__file__).resolve().parents[1] / "13715765820790864929_legacy"


def text(name):
    return (MISSION / name).read_bytes().decode("utf-8")


def body(source, name):
    match = re.search(r"^" + re.escape(name) + r" = \{\n.*?^\};\n", source, re.S | re.M)
    assert match, name
    return match.group(0)


def test_a_supplier_is_left_to_hal_autofill_before_any_bucket_is_chosen():
    taxonomy = text("ITW_CLASH_HALTaxonomy.sqf")
    assert "ITW_CLASH_HALTaxonomyVersion = 7;" in taxonomy
    classify = body(taxonomy, "ITW_CLASH_HALTaxonomy_fnc_Classify")
    gate = '["transportAmmo","transportFuel","transportRepair"] findIf {getNumber (_vehicleCfg >> _x) > 0}'
    assert gate in classify
    assert classify.index(gate) < classify.index('private _primary = "";')


def test_a_busy_truck_is_waited_for_and_only_a_short_fleet_buys():
    logistics = text("ITW_CLASH_HALLogistics.sqf")
    assert "ITW_CLASH_HALLogisticsVersion = 11;" in logistics
    assert '["ITW_CLASH_LogisticsFleet",2]' in logistics
    usable = body(logistics, "ITW_CLASH_HALLogistics_fnc_UsableGroups")
    assert '_countBusy || {!(_group getVariable ["Busy" + str _group,false])}' in usable
    assert '!(_group getVariable ["Unable",false])' in usable
    evaluate = body(logistics, "ITW_CLASH_HALLogistics_fnc_Evaluate")
    assert '_groundAmmo isEqualTo [] && {(count _groundFleet) < ITW_CLASH_LogisticsFleet}' in evaluate
    assert '_effectiveAirCapacity < _openDemandCount && {(count _airFleet) < ITW_CLASH_LogisticsFleet}' in evaluate
    assert evaluate.count('_providers isEqualTo [] && {(count _fleet) < ITW_CLASH_LogisticsFleet}') == 2


def test_wheeled_aa_and_service_trucks_leave_the_car_rows_before_the_interspersion():
    arrays = text("VehicleArrays.sqf")
    assert '[va_eCarClasses,va_eAAClasses] call _fnClashWheeledAA;' in arrays
    assert '[va_pCarClasses,va_pAAClasses] call _fnClashWheeledAA;' in arrays
    assert 'va_eCarClasses = va_eCarClasses - va_eAmmoClasses - va_eFuelClasses - va_eRepairClasses;' in arrays
    assert 'va_pCarClasses = va_pCarClasses - va_pAmmoClasses - va_pFuelClasses - va_pRepairClasses;' in arrays
    moved = arrays.index('[va_eCarClasses,va_eAAClasses] call _fnClashWheeledAA;')
    assert moved < arrays.index("We need to add them into tanks or cars as needed")
    assert moved < arrays.index('call _fnAttackTransportSplit;')


def test_the_ai_cap_no_longer_holds_a_drop_or_a_wave():
    core = text("ITW_CLASH_Supports.sqf")
    assert "ITW_CLASH_SupportsVersion = 15;" in core
    assert "NO_HEADROOM" not in core
    assert "fnc_Headroom" not in core


def test_a_commander_short_of_cas_steps_down_on_a_limit_that_keeps_cas_funded():
    coverage = text("ITW_CLASH_HALThreatCoverage.sqf")
    assert "ITW_CLASH_HALThreatCoverageVersion = 8;" in coverage
    assert '"ITW_CLASH_ThreatCoverageStepDownWait",120' in coverage
    assert '"ITW_CLASH_ThreatCoverageStepDownInterval",480' in coverage
    step = body(coverage, "ITW_CLASH_HALThreatCoverage_fnc_StepDown")
    assert 'if (_capability isNotEqualTo "ANTI_ARMOR_CAS" && {!_contestedGround}) exitWith {_keep};' in step
    assert 'if (_short <= 0) exitWith {_keep};' in step
    assert '_groundOpen && {_rested} && {_wait > ITW_CLASH_ThreatCoverageStepDownWait}' in step
    assert '["GROUND_ANTI_ARMOR","step-down"]' in step
    assert step.rstrip().endswith('["ANTI_ARMOR_CAS","saving-for-cas"]\n};')
    cover = body(coverage, "ITW_CLASH_HALThreatCoverage_fnc_Cover")
    assert cover.index("ITW_CLASH_HALThreatCoverage_fnc_StepDown") < cover.index("ITW_CLASH_Generation_fnc_ETBFulfil")
    stamp = cover.index('_hq setVariable ["ITW_CLASH_StepDownAt",time]')
    assert stamp > cover.index('if (_status isNotEqualTo "APPROVED") exitWith')
    assert "ITW_CLASH_ETBVersion = 2;" in text("ITW_CLASH_EmergingThreatsBudget.sqf")


def test_the_ai_cap_counts_infantry_and_never_a_vehicle_crew():
    attack = text("ITW_Attack.sqf")
    spawn = body(attack, "ITW_AtkSpawnVeh")
    assert '_crewGrp setVariable ["ITW_CLASH_CapExempt",true];' in spawn
    assert spawn.index("_crewGrp setVariable") > spawn.index("vehicle-crew-transaction-aborted")
    fill_cargo = attack[attack.index("private _fillCargoFn = {"):attack.index("private _contestedObjIndexes = ITW_Zones#ITW_ZoneIndex;")]
    assert "CapExempt" not in fill_cargo
    preinit = text("preInit.sqf")
    assert "ITW_CLASH_CapAccountingVersion = 2;" in preinit
    exempt = preinit[preinit.index("ITW_CLASH_Cap_fnc_GroupIsExempt = {"):preinit.index("ITW_CLASH_Cap_fnc_ExemptUnits = {")]
    assert 'getVariable ["ITW_CLASH_VehicleCrewGroup",false]' in exempt


def test_a_cargo_truck_leaves_car_attack_after_the_last_split_and_stays_in_dual():
    arrays = text("VehicleArrays.sqf")
    filtered = arrays.index("va_pCarClassesAttack = va_pCarClassesAttack call _fnClashNoCargoTrucks;")
    assert "va_eCarClassesAttack = va_eCarClassesAttack call _fnClashNoCargoTrucks;" in arrays
    assert arrays.rindex('["va_pCarClasses",_i] call _fnAttackTransportSplit') < filtered
    assert filtered < arrays.index("ITW_ParamAttackCarSpawnAdjustment   == 0")
    assert '!(_class isKindOf "Truck_F")' in arrays
    assert '"VehicleTransport" >> "Carrier" >> "maxLoadMass") <= 0' in arrays
    assert "CarClassesDual call _fnClashNoCargoTrucks" not in arrays


def test_drongos_air_ops_is_told_to_leave_every_aircraft_before_anything_flies():
    guard = text("ITW_CLASH_DrongoAirGuard.sqf")
    assert "ITW_CLASH_DrongoAirGuardVersion = 1;" in guard
    assert 'isClass (configFile >> "CfgPatches" >> "DrongosAirOps")' in guard
    assert 'addMissionEventHandler ["EntityCreated"' in guard
    assert "daoIgnore pushBackUnique (typeOf _vehicle)" in guard
    assert 'daoIgnore pushBack' not in guard.replace("daoIgnore pushBackUnique", "")
    assert "forEach vehicles" in guard
    init = text("init.sqf")
    assert init.index('"ITW_CLASH_DrongoAirGuard.sqf"') < init.index('"ITW_CLASH_SOFDoctrineBootstrap.sqf"')
