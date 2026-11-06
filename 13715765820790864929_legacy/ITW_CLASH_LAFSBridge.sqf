if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_LAFSBridgeStarted",false]) exitWith {true};
ITW_CLASH_LAFSBridgeStarted = true;
ITW_CLASH_LAFSBridgeVersion = 1;
ITW_CLASH_LAFSBridgeReady = false;

/*
    The LAFS bridge: CLASH decides, LAFS flies the attack run.

    Hark, 2026-11-03: "next, we wire up LAFS to cas and strike calls." LAFS
    (Light AI Fire Support, Rimmy, APL-ND) is loaded as a mod and called,
    never copied. Its attack scripts fly a scripted run and steer what they
    drop; the private LAFS_Fixes patch makes bombs, rockets and guns follow the
    vehicle they were aimed at and ends every run. On VR, passive targets, one
    run each: MiG-29 and A-10 bombs killed tanks within 6 s of release, Su-25
    rockets in 12 s; with the patch, moving targets too. HAL's own plane CAS is
    one search-and-destroy waypoint, and the 2026-11-02 game's Su-25s lived
    1.5 to 10 minutes orbiting low over it.

    Nothing of LAFS runs on its own here: no spotter cycle, no group scan, no
    airfield logic. A run is called with _repeatMission true and the group set
    LAFS_var_noAirfield, so LAFS leaves the aircraft to us when it is done.

    Who calls it:
      - HAL CAS (C.L.A.S.H.'s GoAttAir, in the HAL additions): a plane sortie,
        or a helicopter with unguided rockets and no guided anti-tank missile,
        flies up to ITW_CLASH_LAFSPasses LAFS runs in place of the
        search-and-destroy orbit. HAL keeps the target choice, the sortie
        limits (damage, fuel, Busy) and the return and landing.
      - A commander or JTAC bomb pass (supports BOMB): the jet's own loadout
        flies the run instead of scripted Mk82s. GUIDED and CARPET passes stay
        C.L.A.S.H.'s.
    Everything else, or anything LAFS cannot fly (no weapon it uses, no
    target clear of our own people), keeps its C.L.A.S.H. or HAL path.

    LAFS never checks for friendlies near its aim, so every run passes the
    supports' danger-close test first (footprint per mission plus the
    precision margin, the JTAC's on a JTAC call).

    It runs only with both LAFS and the LAFS_Fixes patch loaded on the host:
    unpatched, a plane CAS run never ends and every bomb leaves a script
    running for the rest of the mission.
*/

ITW_CLASH_LAFSEnabled = missionNamespace getVariable ["ITW_CLASH_LAFSEnabled",true];
// Runs per HAL sortie before HAL's own return leg.
ITW_CLASH_LAFSPasses = missionNamespace getVariable ["ITW_CLASH_LAFSPasses",3];
// One run, from the call to LAFS handing the aircraft back.
ITW_CLASH_LAFSPassTimeout = missionNamespace getVariable ["ITW_CLASH_LAFSPassTimeout",300];
// How far from HAL's ordered position a sortie looks for its next target.
ITW_CLASH_LAFSSearchRadius = missionNamespace getVariable ["ITW_CLASH_LAFSSearchRadius",1500];
// A strike's contact goes to LAFS as the vehicle, which it then tracks, only
// when someone of ours saw it this recently; otherwise as its reported position.
ITW_CLASH_LAFSContactMaxAge = missionNamespace getVariable ["ITW_CLASH_LAFSContactMaxAge",60];
// Classes LAFS flew but could not fire (fnc_LearnNoFire): class -> missions.
ITW_CLASH_LAFSNoFire = missionNamespace getVariable ["ITW_CLASH_LAFSNoFire",createHashMap];
// HAL's own sortie limits (GoAttAir, HeliAttack).
ITW_CLASH_LAFSMaxDamage = missionNamespace getVariable ["ITW_CLASH_LAFSMaxDamage",0.5];
ITW_CLASH_LAFSMinFuel = missionNamespace getVariable ["ITW_CLASH_LAFSMinFuel",0.3];
// Danger-close footprint per mission: what lands, plus the radius LAFS
// itself looks around the aim for something better to hit.
ITW_CLASH_LAFSFootprints = missionNamespace getVariable ["ITW_CLASH_LAFSFootprints",createHashMapFromArray [
    ["PlaneBomb",100],["PlaneRockets",80],["PlaneGun",60],["HeliRockets",80]
]];

ITW_CLASH_LAFS_fnc_Log = {
    params ["_event",["_payload",[]]];
    if (!isNil "ITW_CLASH_DualHAL_fnc_Log") then {
        ["lafs-" + _event,_payload] call ITW_CLASH_DualHAL_fnc_Log;
    } else {
        diag_log format ["CLASH LAFS | %1 | %2",_event,_payload];
    };
};

ITW_CLASH_LAFS_fnc_Ready = {
    ITW_CLASH_LAFSEnabled && {ITW_CLASH_LAFSBridgeReady}
};

/*
    What the aircraft can still fire, read from its loaded weapons the way the
    LAFS runs pick theirs: bomb launchers or bomb ammo; unguided rocket pods;
    cannons and machine guns. A weapon with a locking magazine is never a
    rocket. Guided anti-tank missiles are counted so a helicopter carrying
    them keeps C.L.A.S.H.'s own sortie, where the gunner uses them.
*/
ITW_CLASH_LAFS_fnc_Loadout = {
    params ["_veh"];
    private _has = createHashMapFromArray [["bombs",false],["rockets",false],["guns",false],["guidedAT",false]];
    // `weapons` lists only the gunner's seat on anything that has one. The
    // LAFS rocket run for helicopters reads the pilot's and gunner's turrets
    // too; the LAFS_Fixes plane runs read every seat and fire each weapon from
    // the seat that owns it (two-seat jets like the pook Su-24 hang their
    // pylons on the back seat). Pylon racks report no ammo through `ammo`, so
    // a weapon counts as loaded when any loaded magazine feeds it, as the
    // LAFS_Fixes ammo count does.
    private _weapons = weapons _veh;
    private _seats = if (_veh isKindOf "Helicopter") then {
        private _gunner = gunner _veh;
        [[-1]] + ([[],[(assignedVehicleRole _gunner) param [1,[0]]]] select !isNull _gunner)
    } else {
        [[-1]] + allTurrets [_veh,false]
    };
    {_weapons append (_veh weaponsTurret _x)} forEach _seats;
    _weapons = _weapons arrayIntersect _weapons;
    private _loaded = ((magazinesAllTurrets _veh) select {(_x#2) > 0}) apply {_x#0};
    {
        private _weapon = _x;
        private _feeds = compatibleMagazines _weapon;
        if (
            (_veh ammo _weapon) <= 0
            && {(_loaded findIf {
                _x in _feeds || {(getText (configFile >> "CfgMagazines" >> _x >> "pylonWeapon")) == _weapon}
            }) < 0}
        ) then {continue};
        private _parents = [configFile >> "CfgWeapons" >> _weapon,true] call BIS_fnc_returnParents;
        private _magazines = getArray (configFile >> "CfgWeapons" >> _weapon >> "magazines");
        private _ammo = _magazines apply {getText (configFile >> "CfgMagazines" >> _x >> "ammo")};
        // A drop tank's ammo inherits BombCore and does no damage; LAFS_Fixes
        // leaves such stores out of a run, so they are not weapons here either.
        if ((_ammo findIf {
            ((getNumber (configFile >> "CfgAmmo" >> _x >> "hit")) + (getNumber (configFile >> "CfgAmmo" >> _x >> "indirectHit"))) >= 5
        }) < 0) then {continue};
        private _locks = (_ammo findIf {
            private _a = configFile >> "CfgAmmo" >> _x;
            getNumber (_a >> "airLock") == 2
            || {getNumber (_a >> "irLock") == 1}
            || {getNumber (_a >> "laserLock") == 1}
            || {getNumber (_a >> "weaponLockSystem") != 0}
        }) >= 0;
        private _bombLauncher = (["weapon_LGBLauncherBase","weapon_SDBLauncher","Mk82BombLauncher"] findIf {_x in _parents}) >= 0;
        private _bombAmmo = (_ammo findIf {"BombCore" in ([configFile >> "CfgAmmo" >> _x,true] call BIS_fnc_returnParents)}) >= 0;
        switch (true) do {
            case (_bombLauncher || {_bombAmmo}): {_has set ["bombs",true]};
            case (
                (["missiles_DAR","missiles_DAGR","rockets_Skyfire"] findIf {_x in _parents}) >= 0
                || {!_locks && {"RocketPods" in _parents}}
            ): {_has set ["rockets",true]};
            case ("CannonCore" in _parents || {"MGunCore" in _parents}): {_has set ["guns",true]};
            case (_locks && {(_ammo findIf {
                (toLowerANSI getText (configFile >> "CfgAmmo" >> _x >> "simulation")) isEqualTo "shotmissile"
                && {getNumber (configFile >> "CfgAmmo" >> _x >> "airLock") != 2}
            }) >= 0}): {_has set ["guidedAT",true]};
            default {};
        };
    } forEach _weapons;
    _has
};

/*
    The LAFS run for this aircraft now, or "". A plane: bombs, then rockets,
    then guns. A helicopter: rockets, and only without a guided anti-tank
    missile aboard.
*/
ITW_CLASH_LAFS_fnc_Mission = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh}) exitWith {""};
    private _noFire = ITW_CLASH_LAFSNoFire getOrDefault [typeOf _veh,[]];
    private _has = [_veh] call ITW_CLASH_LAFS_fnc_Loadout;
    private _mission = "";
    if (_veh isKindOf "Plane") then {
        _mission = switch (true) do {
            case (_has get "bombs" && {!("PlaneBomb" in _noFire)}): {"PlaneBomb"};
            case (_has get "rockets" && {!("PlaneRockets" in _noFire)}): {"PlaneRockets"};
            case (_has get "guns" && {!("PlaneGun" in _noFire)}): {"PlaneGun"};
            default {""};
        };
    } else {
        if (
            _veh isKindOf "Helicopter"
            && {_has get "rockets"}
            && {!(_has get "guidedAT")}
            && {!("HeliRockets" in _noFire)}
        ) then {
            _mission = "HeliRockets";
        };
    };
    _mission
};

/*
    Aircraft LAFS flew but could not fire: class -> runs it fired nothing on.
    The 2026-11-03 game's pook Su-24 flew a LAFS bomb run and dropped nothing:
    its pylons are the navigator's, and LAFS fired every plane run from the
    pilot's seat. LAFS_Fixes now fires from the seat that owns the weapon; for
    anything else LAFS cannot fire, a run that ends with nothing fired, the
    aircraft alive and its target still there adds the class here, so from
    then on it flies the C.L.A.S.H. or HAL path instead.
*/
ITW_CLASH_LAFS_fnc_LearnNoFire = {
    params ["_veh","_mission","_why","_shots","_target"];
    if (_why isNotEqualTo "done" || {_shots > 0} || {isNull _veh} || {!alive _veh}) exitWith {false};
    if (_target isEqualType objNull && {isNull _target || {!alive _target}}) exitWith {false};
    private _class = typeOf _veh;
    private _missions = ITW_CLASH_LAFSNoFire getOrDefault [_class,[]];
    if (_mission in _missions) exitWith {false};
    _missions pushBack _mission;
    ITW_CLASH_LAFSNoFire set [_class,_missions];
    ["no-fire-learned",[_class,_mission]] call ITW_CLASH_LAFS_fnc_Log;
    true
};

ITW_CLASH_LAFS_fnc_Function = {
    params ["_mission"];
    private _name = switch (_mission) do {
        case "PlaneBomb": {"LAFS_fnc_planeBombMission"};
        case "PlaneRockets": {"LAFS_fnc_planeRocketMission"};
        case "PlaneGun": {"LAFS_fnc_planeGunMission"};
        case "HeliRockets": {"LAFS_fnc_heliRocketMission"};
        default {""};
    };
    if (_name isEqualTo "") exitWith {nil};
    missionNamespace getVariable _name
};

// Danger close, by the supports' own test when they are loaded.
ITW_CLASH_LAFS_fnc_DangerClose = {
    params ["_side","_position","_mission",["_jtac",false]];
    private _footprint = ITW_CLASH_LAFSFootprints getOrDefault [_mission,100];
    if (!isNil "ITW_CLASH_Supports_fnc_DangerClose" && {!isNil "ITW_CLASH_Supports_fnc_Friendlies"}) exitWith {
        [[_side] call ITW_CLASH_Supports_fnc_Friendlies,_position,_footprint,"BOMB",_jtac] call
            ITW_CLASH_Supports_fnc_DangerClose
    };
    (allUnits findIf {
        alive _x
        && {(side group _x) isEqualTo _side}
        && {((getPosATL vehicle _x)#2) < 50}
        && {((vehicle _x) distance2D _position) <= (_footprint + 150)}
    }) >= 0
};

/*
    One LAFS run. _target is an object (LAFS_Fixes follows it) or a position.
    Returns [why it ended, shots fired]: "done", "lost" (aircraft or crew
    gone), "taken" ([_stopArg] call _stop said so), "timeout".
*/
ITW_CLASH_LAFS_fnc_Fly = {
    params ["_veh","_mission","_target","_side",["_stop",{false}],["_stopArg",objNull],["_home",[]]];
    private _function = [_mission] call ITW_CLASH_LAFS_fnc_Function;
    if (isNil "_function") exitWith {["no-function",0]};
    private _group = group driver _veh;
    private _enemies = [west,east,resistance] select {
        _x isNotEqualTo _side && {!([_x,_side] call BIS_fnc_sideIsFriendly)}
    };
    if (_home isEqualTo []) then {_home = getPosATL _veh};
    _group setVariable ["LAFS_var_noAirfield",true,true];
    _group setVariable ["LAFS_var_homeAirfield",_home,true];
    _group setVariable ["LAFS_var_freeForCASMission",false,true];
    if (_target isEqualType objNull) then {
        _group reveal [_target,4];
        {_group reveal [_x,2]} forEach (units group _target);
    };
    _veh setVariable ["ITW_CLASH_LAFSShots",0];
    private _fired = _veh addEventHandler ["Fired",{
        params ["_unit","","","","_ammo"];
        if ((toLowerANSI getText (configFile >> "CfgAmmo" >> _ammo >> "simulation")) in ["shotcm","shotsmoke","shotsmokex","shotilluminating"]) exitWith {};
        _unit setVariable ["ITW_CLASH_LAFSShots",(_unit getVariable ["ITW_CLASH_LAFSShots",0]) + 1];
    }];
    private _kind = if (_veh isKindOf "Helicopter") then {"AttackHeli"} else {"Plane"};
    private _handle = [
        [_group,_kind,_mission],[_target,0,0,0,1,0],100,0,_enemies,_side,[_side],true
    ] spawn _function;
    private _deadline = time + ITW_CLASH_LAFSPassTimeout;
    private _why = "";
    waitUntil {
        sleep 1;
        _why = switch (true) do {
            case (scriptDone _handle): {"done"};
            case (!alive _veh || {!canMove _veh} || {({alive _x} count crew _veh) < 1}): {"lost"};
            case ([_stopArg] call _stop): {"taken"};
            case (time > _deadline): {"timeout"};
            default {""};
        };
        _why isNotEqualTo ""
    };
    if (!scriptDone _handle) then {terminate _handle};
    private _shots = _veh getVariable ["ITW_CLASH_LAFSShots",0];
    if (!isNull _veh) then {_veh removeEventHandler ["Fired",_fired]};
    [_veh,_mission,_why,_shots,_target] call ITW_CLASH_LAFS_fnc_LearnNoFire;
    [_why,_shots]
};

/*
    The next thing a HAL sortie hits: HAL's own target while it is on the
    ground and alive; otherwise what the crew or HAL's known-enemy list has
    near the ordered position, vehicles before infantry, nearest first. Never
    one inside our own people's line. Every candidate is already known (HAL's
    list, the crew's own targets), so no knowsAbout test: an Altis run showed
    a reveal on an aircraft 6 km out reading 0.
*/
ITW_CLASH_LAFS_fnc_PickTarget = {
    params ["_group","_hq","_target","_center","_mission"];
    private _side = side _group;
    private _ok = {
        params ["_object"];
        !isNull _object
        && {alive _object}
        && {!(_object isKindOf "Air")}
        && {((getPosATL _object)#2) < 10}
        && {!([_side,getPosATL _object,_mission] call ITW_CLASH_LAFS_fnc_DangerClose)}
    };
    if (!isNull _target && {[vehicle _target] call _ok}) exitWith {vehicle _target};
    private _pool = [];
    {
        {_pool pushBackUnique (vehicle _x)} forEach ((_x targets [true,ITW_CLASH_LAFSSearchRadius + (_x distance2D _center)]) select {
            (_x distance2D _center) <= ITW_CLASH_LAFSSearchRadius
        });
    } forEach ((units _group) select {alive _x});
    {
        private _lead = vehicle leader _x;
        if ((_lead distance2D _center) <= ITW_CLASH_LAFSSearchRadius) then {_pool pushBackUnique _lead};
    } forEach (_hq getVariable ["RydHQ_KnEnemiesG",[]]);
    _pool = _pool select {[_x] call _ok};
    if (_pool isEqualTo []) exitWith {objNull};
    private _vehicles = _pool select {!(_x isKindOf "Man")};
    private _choose = [_pool,_vehicles] select (_vehicles isNotEqualTo []);
    ([_choose,[],{_x distance2D _center},"ASCEND"] call BIS_fnc_sortBy)#0
};

// Whether C.L.A.S.H.'s GoAttAir hands this HAL sortie to LAFS.
ITW_CLASH_LAFS_fnc_WantsSortie = {
    params ["_group","_target","_flight"];
    if !(call ITW_CLASH_LAFS_fnc_Ready) exitWith {false};
    if (isPlayer (leader _group) || {_flight isEqualTo []}) exitWith {false};
    if (!isNull _target && {(vehicle _target) isKindOf "Air"}) exitWith {false};
    (_flight findIf {([_x] call ITW_CLASH_LAFS_fnc_Mission) isEqualTo ""}) < 0
};

/*
    A HAL CAS sortie flown as LAFS runs. Returns [alive, reason] the way
    HeliAttack_fnc_Fly does: alive false when the group is gone or someone
    else has taken it (HAL's MIA or Break, a CLASH withdrawal, Busy cleared),
    so GoAttAir leaves that owner's orders alone and skips its return leg.
*/
ITW_CLASH_LAFS_fnc_HALSortie = {
    params ["_group","_hq","_target","_ordered","_flight"];
    private _id = str _group;
    private _veh = _flight#0;
    private _center = [_ordered#0,_ordered#1,0];
    private _started = time;
    private _taken = {
        params ["_group"];
        isNull _group
        || {_group getVariable ["RydHQ_MIA",false]}
        || {_group getVariable ["Break",false]}
        || {_group getVariable ["ITW_CLASH_Withdrawing",false]}
        || {!(_group getVariable ["Busy" + str _group,false])}
    };
    private _reason = "";
    private _passes = 0;
    private _shots = 0;
    while {_reason isEqualTo ""} do {
        _reason = switch (true) do {
            case (isNull _group || {!alive _veh} || {!canMove _veh}): {"lost"};
            case ([_group] call _taken): {"released"};
            case ((damage _veh) > ITW_CLASH_LAFSMaxDamage || {(fuel _veh) < ITW_CLASH_LAFSMinFuel}): {"rtb-condition"};
            case (_passes >= ITW_CLASH_LAFSPasses): {"passes"};
            default {""};
        };
        if (_reason isNotEqualTo "") then {continue};
        private _mission = [_veh] call ITW_CLASH_LAFS_fnc_Mission;
        if (_mission isEqualTo "") then {_reason = "winchester"; continue};
        private _aim = [_group,_hq,_target,_center,_mission] call ITW_CLASH_LAFS_fnc_PickTarget;
        if (isNull _aim) then {_reason = "no-target"; continue};
        ["pass",[_id,typeOf _veh,_mission,typeOf _aim,round (_aim distance2D _center),_passes + 1]] call ITW_CLASH_LAFS_fnc_Log;
        ([_veh,_mission,_aim,side _group,_taken,_group,getPosATL leader _hq] call
            ITW_CLASH_LAFS_fnc_Fly) params ["_why","_fired"];
        _passes = _passes + 1;
        _shots = _shots + _fired;
        ["pass-end",[_id,_mission,_why,_fired,alive _aim]] call ITW_CLASH_LAFS_fnc_Log;
        if (_why isEqualTo "lost") then {_reason = "lost"};
        if (_why isEqualTo "taken") then {_reason = "released"};
        if (_why isEqualTo "no-function") then {_reason = "no-function"};
        _target = objNull;
    };
    private _alive = !(_reason in ["lost","released"]);
    ["sortie-end",[_id,typeOf _veh,_reason,_passes,_shots,round (time - _started)]] call ITW_CLASH_LAFS_fnc_Log;
    [_alive,_reason]
};

/*
    A commander or JTAC bomb pass flown by LAFS. Returns the strike executor's
    [state, detail]: ["DONE", ...] once anything was fired; ["BREAKOFF", ...]
    with nothing fired and the jet alive, so the money comes back; ["LOST",
    ...] when the jet is gone; [] when LAFS cannot fly it, so the C.L.A.S.H.
    pass runs instead.
*/
ITW_CLASH_LAFS_fnc_StrikePass = {
    params ["_support","_veh","_group"];
    if !(call ITW_CLASH_LAFS_fnc_Ready) exitWith {[]};
    private _mission = [_veh] call ITW_CLASH_LAFS_fnc_Mission;
    if (_mission isEqualTo "") exitWith {
        ["strike-native",[_support get "id",typeOf _veh,"no-lafs-weapon"]] call ITW_CLASH_LAFS_fnc_Log;
        []
    };
    private _side = _support get "side";
    private _jtac = !isNull (_support getOrDefault ["controller",grpNull]);
    private _aim = +(_support get "aim");
    /*
        The contacts the call was made on, as our side has them: where they were
        reported, clear of our people, nearest the aim. LAFS_Fixes steers each
        bomb at the live vehicle it is given, so the vehicle itself goes only
        to a contact someone saw within ITW_CLASH_LAFSContactMaxAge; an older
        one gets its reported position, as C.L.A.S.H.'s own pass would not drop
        on a target the jet had not acquired (Hark, 2026-11-03).
    */
    private _candidates = [];
    if (!isNil "ITW_CLASH_Knowledge_fnc_Record") then {
        {
            private _record = [_side,_x] call ITW_CLASH_Knowledge_fnc_Record;
            private _entity = _record getOrDefault ["entity",objNull];
            private _reported = _record getOrDefault ["position",[]];
            if (
                !isNull _entity
                && {alive _entity}
                && {!((vehicle _entity) isKindOf "Air")}
                && {_reported isEqualType [] && {count _reported >= 2}}
            ) then {
                private _age = time - (_record getOrDefault ["seenAt",-1e10]);
                _candidates pushBack [
                    [_reported#0,_reported#1,0],
                    if (_age <= ITW_CLASH_LAFSContactMaxAge) then {vehicle _entity} else {objNull}
                ];
            };
        } forEach ((_support get "target") getOrDefault ["keys",[]]);
    };
    _candidates = _candidates select {!([_side,_x#0,_mission,_jtac] call ITW_CLASH_LAFS_fnc_DangerClose)};
    private _target = if (_candidates isEqualTo []) then {
        if ([_side,_aim,_mission,_jtac] call ITW_CLASH_LAFS_fnc_DangerClose) then {[]} else {_aim}
    } else {
        (([_candidates,[],{(_x#0) distance2D _aim},"ASCEND"] call BIS_fnc_sortBy)#0) params ["_reported","_object"];
        [_object,_reported] select (isNull _object)
    };
    if (_target isEqualTo []) exitWith {
        ["strike-danger-close",[_support get "id",typeOf _veh,_mission]] call ITW_CLASH_LAFS_fnc_Log;
        ["BREAKOFF","lafs-danger-close"]
    };
    ["strike",[
        _support get "id",_support get "sign",typeOf _veh,_mission,
        if (_target isEqualType objNull) then {typeOf _target} else {"position"},_jtac
    ]] call ITW_CLASH_LAFS_fnc_Log;
    ([_veh,_mission,_target,_side,{false},objNull,_support getOrDefault ["spawn",[]]] call ITW_CLASH_LAFS_fnc_Fly) params ["_why","_fired"];
    ["strike-end",[_support get "id",_mission,_why,_fired,
        if (_target isEqualType objNull) then {alive _target} else {-1}
    ]] call ITW_CLASH_LAFS_fnc_Log;
    switch (true) do {
        case (_why isEqualTo "lost" && {_fired == 0}): {["LOST","aircraft-lost"]};
        case (_fired > 0): {["DONE",format ["lafs-%1-%2",toLowerANSI _mission,_fired]]};
        default {["BREAKOFF",format ["lafs-%1",_why]]};
    }
};

// LAFS reads these for its map markers; a run without them errors at its first line.
{
    if (isNil {missionNamespace getVariable format ["LAFS_var_DebugCheck_%1",_x]}) then {
        missionNamespace setVariable [format ["LAFS_var_DebugCheck_%1",_x],false,true];
    };
    if (isNil {missionNamespace getVariable format ["LAFS_var_SoftDebugCheck_%1",_x]}) then {
        missionNamespace setVariable [format ["LAFS_var_SoftDebugCheck_%1",_x],false,true];
    };
} forEach [west,east,resistance];

private _lafs = !isNil "LAFS_fnc_planeBombMission";
private _fixes = isClass (configFile >> "CfgPatches" >> "LAFS_Fixes_Private");
ITW_CLASH_LAFSBridgeReady = _lafs && {_fixes};
if (!ITW_CLASH_LAFSBridgeReady) then {
    diag_log format [
        "CLASH BOOT | WARNING | lafs-bridge-off | lafs=%1 fixes=%2 | HAL CAS and bomb passes keep their own paths",
        _lafs,_fixes
    ];
};
diag_log format [
    "CLASH BOOT | lafs-bridge-ready | version=%1 active=%2 enabled=%3 passes=%4 passTimeout=%5 search=%6 halCAS=plane,heli-rockets strike=BOMB native=GUIDED,CARPET dangerClose=supports",
    ITW_CLASH_LAFSBridgeVersion,
    ITW_CLASH_LAFSBridgeReady,
    ITW_CLASH_LAFSEnabled,
    ITW_CLASH_LAFSPasses,
    ITW_CLASH_LAFSPassTimeout,
    ITW_CLASH_LAFSSearchRadius
];
true
