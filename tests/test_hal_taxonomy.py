"""CLASH authors the class buckets HAL reads.

HAL composes every bucket as

    RHQ_<b> + RYD_WS_<b>_class - RHQs_<b>
    autofill   curated seed      exclusion

(HQSitRep.sqf:116 onward, HAC_fnc.sqf:5483). All three are plain
mission-namespace arrays and RHQs_* starts empty, so seeding and excluding is a
sanctioned interface rather than a mod edit.

The curated lists are vanilla-era: 15 of the 61 classes run4 fielded were
absent, including both Rooikat variants, the AT Prowler, the LAT rifleman and
the Littlebird. HAL's autofill does cover them, so this is not a rescue - it is
a better-informed source for the part CLASH already decides, since
ProtectionGrade is a concept HAL has no equivalent of.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MISSION = ROOT / "13715765820790864929_legacy"


def text(name: str) -> str:
    return (MISSION / name).read_text(encoding="utf-8")


def taxonomy() -> str:
    return text("ITW_CLASH_HALTaxonomy.sqf")


def function_body(source: str, name: str) -> str:
    start = source.index(f"{name} = {{")
    depth = 0
    i = source.index("{", start)
    while i < len(source):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start:i + 1]
        i += 1
    raise AssertionError(f"unterminated {name}")


def code_only(body: str) -> str:
    body = re.sub(r"/\*.*?\*/", " ", body, flags=re.S)
    return re.sub(r"//[^\n]*", " ", body)


# --- the interface -------------------------------------------------------

def test_it_writes_hals_own_arrays_and_never_the_mod():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Apply"))
    assert '"RYD_WS_" + _bucket + "_class"' in body
    assert '"RHQs_" + _bucket' in body


def test_hal_is_not_edited():
    hal = ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAL" / "HQSitRep.sqf"
    assert "ITW_CLASH" not in hal.read_text(encoding="utf-8", errors="ignore")


def test_a_bucket_is_never_both_seeded_and_excluded():
    """RHQs_* subtracts from the composed list, so doing both cancels our seed."""
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Apply"))
    start = body.index("if (_bucket in _mine) then {")
    mine = body[start:body.index("} else {", start)]
    assert "_exclude = _exclude - [_class]" in mine
    assert "_seed pushBack _class" in mine
    other = body[body.index("} else {", start):]
    assert "_seed = _seed - [_class]" in other
    assert "_exclude pushBack _class" in other


def test_it_only_speaks_for_the_buckets_it_declares():
    source = taxonomy()
    body = code_only(function_body(source, "ITW_CLASH_HALTaxonomy_fnc_Apply"))
    assert "ITW_CLASH_HALTaxonomyPrimaries + ITW_CLASH_HALTaxonomyCapabilities" in body
    # Recon, SpecFor, Cargo and Crew are semantic or outside what CLASH reads,
    # so they stay with the autofill and must not appear in either list.
    declared = source[source.index("ITW_CLASH_HALTaxonomyPrimaries ="):
                      source.index("ITW_CLASH_HALTaxonomy_fnc_Log")]
    # v4's one exception is declared on its own and only ever excluded (see
    # the pylon-only aircraft tests below), so it is left out of this scan.
    declared = re.sub(r'ITW_CLASH_HALTaxonomyPylonAirExclusions = \[[^\]]*\];', "", declared)
    for untouched in ("recon", "specFor", "Cargo", "Crew", "Support", "Other"):
        assert untouched not in declared, untouched


# --- the autofill interaction -------------------------------------------

def test_every_primary_is_one_of_the_eleven_that_suppress_autofill():
    """RYD_PresentRHQ only classifies classes absent from RYD_WS_AllClasses.

    AllClasses is built from Inf + Art + HArmor + MArmor + LArmor + Cars + Air
    + Naval + Static + Support + Other (HAC_fnc2.sqf:2177). A primary bucket
    outside that set would not suppress the autofill, so the class would be
    classified twice and could land in two contradictory buckets.
    """
    hal = (ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAC_fnc2.sqf").read_text(
        encoding="utf-8", errors="ignore")
    line = [l for l in hal.splitlines() if "RYD_WS_AllClasses = RYD_WS_Inf_class" in l][0]
    suppressing = set(re.findall(r"RYD_WS_(\w+?)_class", line))

    source = taxonomy()
    primaries = re.search(r'ITW_CLASH_HALTaxonomyPrimaries = \[([^\]]*)\]', source).group(1)
    for bucket in re.findall(r'"(\w+)"', primaries):
        assert bucket in suppressing, f"{bucket} does not suppress the autofill"


def test_capability_buckets_are_knowingly_not_suppressing():
    # LArmorAT, ATinf, AAinf, StaticAA and StaticAT are NOT in AllClasses, which
    # is exactly why every class also gets a primary bucket.
    hal = (ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAC_fnc2.sqf").read_text(
        encoding="utf-8", errors="ignore")
    line = [l for l in hal.splitlines() if "RYD_WS_AllClasses = RYD_WS_Inf_class" in l][0]
    suppressing = set(re.findall(r"RYD_WS_(\w+?)_class", line))
    source = taxonomy()
    caps = re.search(r'ITW_CLASH_HALTaxonomyCapabilities = \[([^\]]*)\]', source).group(1)
    for bucket in re.findall(r'"(\w+)"', caps):
        assert bucket not in suppressing, bucket


def test_a_classified_class_always_gets_a_primary():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert 'if (_primary isEqualTo "") exitWith {[]}' in body


# --- the classification itself ------------------------------------------

def test_armour_is_decided_by_grade_plus_corroboration():
    """Grade alone was not enough, and this test used to say it was.

    run5 disproved it: config `armor` in Arma is structural hitpoints rather
    than protection, so grade 1 held the Rooikat and Marshall together with
    truck_01_transport, truck_01_covered, three MRAPs and the armed Prowler.
    HAL's own autofill puts those Car-based classes in RHQ_Cars correctly, so
    the module was overriding a right answer with a worse one.

    Light armour now needs grade AND either a chassis the engine itself calls
    armour or the ability to fight armour. Note isKindOf is inheritance, not a
    name list, so the no-hardcoded-classnames rule still holds - that part of
    the old name was right.
    """
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert "ITW_CLASH_AirPicture_fnc_ProtectionGrade" in body
    # HArmor also gained an anti-armour requirement in v3, so this checks the
    # branch's components rather than one exact line. See
    # tests/test_run5_followups.py for why: HArmor is the pool HAL sends at
    # tanks, so a heavily armoured vehicle that cannot hurt armour is demoted.
    harmor = body[:body.index('{"HArmor"}')]
    assert "_grade >= 2" in harmor
    assert 'isKindOf "Tank"' in harmor
    assert "_antiArmor" in harmor
    assert '_grade >= 1 && {_armouredChassis || {_antiArmor}}): {"LArmor"}' in body
    assert 'default {"Cars"}' in body
    # The form that admitted trucks is gone for good.
    assert '_grade >= 1): {"LArmor"}' not in body


def test_larmorat_is_a_promotion_for_light_armour_only():
    """HAL's anti-armour pool is [airCAS, HArmorG, LArmorATG, ATInfG]
    (HAC_fnc.sqf:1382). LArmorG is absent, so plain light armour is never sent
    at tanks and LArmorAT is the exception that promotes a light hull which can
    kill armour into the response.

    A tank is already in HArmor, which is already in that pool at the same
    weight, so adding it to LArmorAT as well would enter the same vehicle twice
    and double its dispatch weight against armour.
    """
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert 'if (_primary isEqualTo "LArmor" && {_fightsArmour}) then {' in body
    # The grade-only form double-counted tank destroyers.
    assert 'if (_grade >= 1 && {_antiArmor}) then {_capabilities pushBack "LArmorAT"}' not in body


def test_a_soft_vehicle_with_a_launcher_is_not_promoted():
    # A grade-0 hull gets primary Cars, so it can never reach the LArmor arm.
    # That pool is what HAL dispatches at armour; a Prowler AT in it is the
    # "AT truck drives at a tank" behaviour we removed once already.
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    promotion = body.index('_primary isEqualTo "LArmor" && {_fightsArmour}')
    primary = body.index('default {"Cars"}')
    assert primary < promotion, "the primary must be settled before promoting"


def test_the_promotion_is_what_hal_cannot_reach_on_its_own():
    """The substantive difference, and the reason this module exists.

    HAL decides AT by guidance:
        _isAT = ((irLock + laserLock) > 0) and ...      HAC_fnc2.sqf
    CLASH decides it by role, from BI's own AI usage hint:
        (floor (_flags / 512)) mod 2 == 1               aiAmmoUsageFlags

    A tank gun firing APFSDS has no irLock and no laserLock, so a gun-armed
    wheeled AFV is not AT to HAL, is therefore never promoted into LArmorAT,
    and sits in LArmor - which is not in the anti-armour pool at all. HAL will
    not send it against tanks. This module will.
    """
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert "ITW_CLASH_AirPicture_fnc_ClassProfile" in body
    # Which routes to IsAntiArmourAmmo, not to any lock test.
    profile = code_only(function_body(text("ITW_CLASH_AirPicture.sqf"),
                                      "ITW_CLASH_AirPicture_fnc_ClassProfile"))
    assert "ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo" in profile
    assert "irLock" not in profile and "laserLock" not in profile


def test_artillery_is_decided_by_its_scanner():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert "artilleryScanner" in body
    assert body.index("artilleryScanner") < body.index('"HArmor"')


def test_no_hard_coded_class_lists():
    """The whole point: this has to survive the port to a new faction."""
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert not re.search(r'"[boi]_[a-z0-9_]+_f"', body, re.I), "hard-coded classname"
    assert "ITW_CLASH_AirPicture_fnc_ClassProfile" in body


def test_infantry_at_and_aa_come_from_the_weapon_profile():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    start = body.index("if (_isMan) then {")
    man = body[start:body.index("} else {", start)]
    assert '_capabilities pushBack "ATinf"' in man
    assert '_capabilities pushBack "AAinf"' in man
    assert '_primary = "Inf"' in man


def test_guided_versus_unguided_at_is_not_faked_here():
    """Hark's portability requirement, deliberately deferred rather than
    half-answered: HAL's ATinf bucket cannot express the distinction, so
    asserting it here would hide the problem."""
    source = taxonomy()
    assert "Guided versus unguided" in source
    body = code_only(function_body(source, "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    # v7 reads antiAirMissile for vehicles (AA carriers leave the AT pools);
    # the infantry decision still does not.
    start = body.index("if (_isMan) then {")
    man = body[start:body.index("} else {", start)]
    assert "antiAirMissile" not in man
    assert "AmmoIsGuided" not in body


# --- cost and safety ----------------------------------------------------

def test_a_class_costs_its_config_walk_once():
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Sweep"))
    assert "if (_class in ITW_CLASH_HALTaxonomyDecided) then {continue}" in sweep
    # Including the ones we decline, or they are retried every poll forever.
    assert 'ITW_CLASH_HALTaxonomyDecided set [_class,["<autofill>",[],-1]]' in sweep


def test_an_unconfident_class_is_left_to_the_autofill():
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Sweep"))
    deferred = sweep[sweep.index("_verdict isEqualTo []"):]
    assert "fnc_Apply" not in deferred[:400]
    assert "deferred" in deferred


def test_every_decision_is_logged():
    # Authority without a record is what cost four runs of inference.
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Sweep"))
    assert '"classified"' in sweep
    assert '"deferred"' in sweep
    assert "_seeded,_excluded" in sweep


def test_advisory_mode_writes_nothing():
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Sweep"))
    advisory = sweep[sweep.index("ITW_CLASH_HALTaxonomyAdvisoryOnly"):]
    gated = advisory[:advisory.index("fnc_Apply")]
    assert "would-classify" in gated
    assert "continue" in gated


def test_the_taxonomy_is_global_not_per_side():
    """The arrays are classname lists every commander reads, so there is no
    per-side taxonomy to build and attempting one would be incoherent."""
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Present"))
    assert "vehicles + allUnits" in body
    assert "side" not in body
    assert "ITW_PlayerSide" not in body


def test_it_is_wired_in_behind_the_usual_guard():
    init = text("init.sqf")
    assert 'fileExists "ITW_CLASH_HALTaxonomy.sqf"' in init
    assert "hal-taxonomy-missing-or-prereq-failed" in init
    # Needs the air picture: ClassProfile and ProtectionGrade live there.
    block = init[init.index("ITW_CLASH_HALTaxonomy.sqf") - 300:]
    assert "_airPictureLoaded" in block[:400]


def test_it_appears_in_the_preflight_manifest():
    assert '["ITW_CLASH_HALTaxonomy","hal taxonomy"' in text("ITW_CLASH_DebugPreflight.sqf")


# --- v4: an aircraft armed only on its pylons ------------------------------
#
# Hark, 2026-10-17: "stub wing helicopters no longer move out". The air-idle
# report had both GUER stub-wing Ghost Hawks on NCAirG and NCCargoG. HAL's
# autofill counts the config magazines and top-level turrets' only, so a rack
# of pylons reads as unarmed, and the Air seed only helps if it lands first.

def hal_autofill() -> str:
    return (ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAC_fnc2.sqf").read_text(
        encoding="utf-8", errors="ignore")


def test_the_armed_test_mirrors_hals_own():
    hal = hal_autofill()
    # HAL's: config magazines plus each top-level turret's, less its flares.
    assert '_mags = getArray (_vehClass2 >> "magazines") + _tMags;' in hal
    assert "_isArmed = (count (_mags - _flareMags)) > 0;" in hal
    assert "RHQ_NCAir pushBackUnique _veh;" in hal
    flares = re.search(r"_flareMags = \[([^\]]*)\];", hal).group(1)
    source = taxonomy()
    ours = re.search(r"ITW_CLASH_HALTaxonomyHALFlareMagazines = \[([^\]]*)\];", source, re.S).group(1)
    assert re.findall(r'"([^"]+)"', flares) == re.findall(r'"([^"]+)"', ours)
    body = code_only(function_body(source, "ITW_CLASH_HALTaxonomy_fnc_PylonOnlyWeapons"))
    assert 'getArray (_cfg >> "magazines")' in body
    assert '("true" configClasses (_cfg >> "Turrets"))' in body
    assert "if ((_halMags - ITW_CLASH_HALTaxonomyHALFlareMagazines) isNotEqualTo []) exitWith {[]};" in body
    # Only then the rack: each pylon's default attachment.
    assert '"TransportPylonsComponent" >> "Pylons"' in body
    assert 'getText (_x >> "attachment")' in body


def test_it_is_excluded_never_seeded():
    source = taxonomy()
    assert 'ITW_CLASH_HALTaxonomyPylonAirExclusions = ["NCAir","NCCargo"];' in source
    body = code_only(function_body(source, "ITW_CLASH_HALTaxonomy_fnc_ArmPylonAir"))
    assert '"RHQs_" + _x' in body
    assert "RYD_WS_" not in body
    # And HAL subtracts that list every situation report, whoever filed first.
    sitrep = (ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAL" / "HQSitRep.sqf").read_text(
        encoding="utf-8", errors="ignore")
    assert "_NCAir_class = RHQ_NCAir + RYD_WS_NCAir_class - RHQs_NCAir;" in sitrep
    assert "_NCCargo_class = RHQ_NCCargo + RYD_WS_NCCargo_class - RHQs_NCCargo;" in sitrep


def test_only_an_air_verdict_is_checked_and_it_is_logged():
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Sweep"))
    assert 'private _rack = if (_primary isEqualTo "Air") then {' in sweep
    assert '"armed-pylon-air"' in sweep
    advisory = sweep[sweep.index("ITW_CLASH_HALTaxonomyAdvisoryOnly"):]
    gated = advisory[:advisory.index("fnc_Apply")]
    assert '"would-arm-pylon-air"' in gated
    assert "ArmPylonAir" not in gated
    assert "ITW_CLASH_HALTaxonomyVersion = 7;" in taxonomy()


# --- v6: infantry AT and AA from the soldier's own launcher ----------------
#
# Run of 2026-11-01: every AFRF AT, LAT, ATGM and AA class was filed plain Inf.
# The faction mods give soldiers their launcher by init-script loadout, so a
# config read sees riflemen, and the Russian commander had no ATInfG or AAInfG.

def test_a_soldier_is_read_for_the_launcher_he_carries():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_LoadoutCapabilities"))
    assert "secondaryWeapon _unit" in body
    assert "compatibleMagazines _launcher" in body
    assert "(magazines _unit) + (secondaryWeaponMagazine _unit)" in body
    # The same ammo tests as the config profile, no class lists.
    assert "ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo" in body
    assert "ITW_CLASH_AirPicture_fnc_IsAntiAirAmmo" in body
    assert not re.search(r'"hark_|"[boi]_[a-z0-9_]+_f"', body, re.I)


def test_only_the_launchers_own_magazines_count():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_LoadoutCapabilities"))
    assert "if !((toLowerANSI _x) in _compatible) then {continue};" in body
    assert 'if (!alive _unit || {_launcher isEqualTo ""}) exitWith {_capabilities};' in body


def test_loadout_promotion_only_adds_and_only_to_infantry():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_LoadoutSweep"))
    assert '(_verdict select 0) isNotEqualTo "Inf"' in body
    assert "private _added = _carried - _capabilities;" in body
    assert "private _now = _capabilities + _added;" in body
    assert "ITW_CLASH_HALTaxonomyLoadoutSamples" in body


def test_loadout_promotion_is_logged_and_respects_advisory_mode():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_LoadoutSweep"))
    advisory = body[body.index("ITW_CLASH_HALTaxonomyAdvisoryOnly"):]
    gated = advisory[:advisory.index("fnc_Apply")]
    assert '"would-promote-from-loadout"' in gated
    assert "continue" in gated
    assert '"promoted-from-loadout"' in body
    assert "_seeded,_excluded" in body


def test_the_loadout_sweep_runs_every_poll():
    source = taxonomy()
    loop = source[source.rindex("while {isNil \"ITW_GameOver\""):]
    assert "call ITW_CLASH_HALTaxonomy_fnc_LoadoutSweep;" in loop
    assert "infantryFromLoadout=true" in source


# --- v7: the engine pass of 2026-11-02 ---------------------------------------

def test_vehicles_are_reclassified_from_what_a_spawned_one_carries():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_WeaponsSweep"))
    assert "ITW_CLASH_AirPicture_fnc_WeaponProfile" in body
    assert "ITW_CLASH_HALTaxonomySeenWeapons set [_class,_seen];" in body
    assert "[_class,_seen] call ITW_CLASH_HALTaxonomy_fnc_Classify" in body
    # Only new information re-decides, so spent missiles change nothing.
    assert "if (_new isEqualTo []) then {continue};" in body
    assert '"reclassified-from-weapons"' in body
    advisory = body[body.index("ITW_CLASH_HALTaxonomyAdvisoryOnly"):]
    assert '"would-reclassify-from-weapons"' in advisory[:advisory.index("fnc_Apply")]
    loop = taxonomy()[taxonomy().rindex('while {isNil "ITW_GameOver"'):]
    assert "call ITW_CLASH_HALTaxonomy_fnc_WeaponsSweep;" in loop


def test_seen_weapons_count_alongside_the_config():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert 'params ["_class",["_seen",createHashMap]];' in body
    assert '(_profile getOrDefault [_key,false]) || {_seen getOrDefault [_key,false]}' in body


def test_an_unarmed_hull_is_cargo_not_a_combat_vehicle():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    unarmed = body[body.index("if (!_armed) exitWith {"):]
    assert '_primary = "Cars";' in unarmed[:300]
    assert '_capabilities pushBack "NCCargo";' in unarmed[:300]
    # HAL's own dispatch takes NCCargoG out of the cars it sends.
    orders = (ROOT / "NR6 Hal" / "addons" / "nr6_hal" / "HAL" / "HQOrders.sqf").read_text(
        encoding="utf-8", errors="ignore")
    assert '(_HQ getVariable ["RydHQ_NCCargoG",[]])' in orders


def test_cargo_seeds_are_ours_to_withdraw_and_never_excluded():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Apply"))
    assert '"RYD_WS_NCCargo_class"' in body
    assert "ITW_CLASH_HALTaxonomyCargoSeeded" in body
    assert "RHQs_NCCargo" not in body


def test_air_defence_missiles_keep_a_vehicle_out_of_the_at_pools():
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    assert "private _fightsArmour = (_tankGun || {_dedicatedATGM}) && {!_antiAirMissile};" in body
    assert "&& {_fightsArmour}\n                            ): {\"HArmor\"};" in body
    assert 'if (_primary isEqualTo "LArmor" && {_fightsArmour}) then {' in body


def test_hunting_armour_is_a_role_not_a_capability():
    """Hark, 2026-11-02: a Bradley that meets a tank defends itself but never
    goes looking for one. Only a tank gun or a dedicated heavy-ATGM carrier
    hunts; a squad aboard (cargo or firing-port seats) or a cannon rules the
    carrier out."""
    body = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_Classify"))
    harmor = body[:body.index(': {"HArmor"};')]
    harmor = harmor[harmor.rindex("case ("):]
    assert "{_tankGun}" in harmor
    assert "private _dedicatedATGM = _heavyATMissile && {!_cannon} && {!_carriesSquad};" in body
    assert 'private _carriesSquad = _seats > 2 || {["manySeats"] call _has};' in body
    assert 'getNumber (_x >> "isPersonTurret") > 0' in body
    assert '(getText (_x >> "proxyType")) isEqualTo "CPCargo"' in body
    sweep = code_only(function_body(taxonomy(), "ITW_CLASH_HALTaxonomy_fnc_WeaponsSweep"))
    assert '"tankGun","heavyATMissile","cannon","manySeats"' in sweep
    assert 'fullCrew [_veh,"",true]' in sweep


def test_the_armour_roles_are_read_off_the_round():
    source = text("ITW_CLASH_AirPicture.sqf")
    assert "ITW_CLASH_AirPictureVersion = 7;" in source
    body = code_only(function_body(source, "ITW_CLASH_AirPicture_fnc_AmmoArmourRole"))
    for name in ["ITW_CLASH_AirPictureTankGunSpeed", "ITW_CLASH_AirPictureHeavyMissilePenetration",
                 "ITW_CLASH_AirPictureCannonHit", '_simulation isEqualTo "shotmissile"', '"submunitionAmmo"']:
        assert name in body, name
    for name in ["ITW_CLASH_AirPicture_fnc_WeaponProfile", "ITW_CLASH_AirPicture_fnc_ClassProfile"]:
        profile = code_only(function_body(source, name))
        assert "ITW_CLASH_AirPicture_fnc_AmmoArmourRole" in profile, name
        assert '["tankGun",false],["heavyATMissile",false],["cannon",false]' in profile, name


def test_a_lobbed_grenade_is_not_anti_armour():
    source = text("ITW_CLASH_DualHALCheckbook.sqf")
    assert "ITW_CLASH_DualHALCheckbookVersion = 11;" in source
    assert 'ITW_CLASH_DualHALGrenadeSpeed = missionNamespace getVariable ["ITW_CLASH_DualHALGrenadeSpeed",250];' in source
    body = code_only(function_body(source, "ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo"))
    gate = body.index('["shotshell","shotsubmunitions"]')
    assert "typicalSpeed" in body[gate:gate + 200]
    assert body.index("exitWith {false};") < body.index("aiAmmoUsageFlags")


def test_a_lobbed_grenade_is_not_a_cannon():
    """The ACV-P's Mk19 (G_40mm_HEDP, hit 100) read as an IFV's autocannon."""
    source = text("ITW_CLASH_AirPicture.sqf")
    body = code_only(function_body(source, "ITW_CLASH_AirPicture_fnc_AmmoArmourRole"))
    cannon = body[:body.index('_role set ["cannon",true];')]
    assert '"ITW_CLASH_DualHALGrenadeSpeed",250' in cannon
    assert 'getNumber (_config >> "typicalSpeed") >=' in cannon
    assert "ITW_CLASH_AirPictureCannonHit" in cannon


def test_the_advanced_msta_never_spawns():
    source = text("VehicleArrays.sqf")
    assert '"ITW_CLASH_SpawnExcludedClasses",["HARK_AFRF_V_rts_2s19adv_r"]' in source
    block = source[source.index("ITW_CLASH_SpawnExcludedClasses ="):]
    for row in ['"Tank"', '"Apc"', '"Car"', '"Arty"', '"ClassesAttack"', '"ClassesDual"', '"ClassesTransport"']:
        assert row in block[:1500], row
    # After the transport splits rebuild the rows, before anything exports them.
    assert source.index("ITW_CLASH_SpawnExcludedClasses =") > source.index("va_eCarClassesAttack = va_eCarClassesAttack call _fnClashNoCargoTrucks;")
