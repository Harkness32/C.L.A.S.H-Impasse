#include "defines.hpp"

if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_CombatDiagnosticsStarted",false]) exitWith {true};

ITW_CLASH_CombatDiagnosticsStarted = true;
ITW_CLASH_CombatDiagnosticsVersion = 5;
ITW_CLASH_CombatDiagnosticsEnabled = true;
ITW_CLASH_CombatDiagnosticsPollInterval = 1.5;
ITW_CLASH_CombatDiagnosticsContactRadius = 200;
ITW_CLASH_CombatDiagnosticsPairCooldown = 5;
ITW_CLASH_CombatDiagnosticsHQInterval = 15;
ITW_CLASH_CombatDiagnosticsGroupSignatures = createHashMap;
ITW_CLASH_CombatDiagnosticsPairLastLog = createHashMap;

/*
    Temporary C.L.A.S.H. / HAL combat diagnostics.

    OBSERVER ONLY. This file deliberately does not issue waypoints, alter combat
    mode, toggle AI features, change enableAttack, mutate HAL candidate lists,
    spawn assets, spend tickets, or change C.L.A.S.H. ownership.

    Goal: explain close-range enemy pass-through / non-engagement incidents.

    The proximity observer is intentionally detection-independent. It finds
    physically hostile groups first and only then records what Arma/HAL believe:
      - side friendliness / captive state
      - attackEnabled
      - TARGET / AUTOTARGET / MOVE / FSM AI features
      - behaviour / combat behaviour / unit combat mode
      - knowsAbout / targetKnowledge / targets / findNearestEnemy
      - exact HAL HQ contact knowledge for the opposing unit/vehicle/group
      - HAL list membership and recon counters
      - Defending / Busy / Unable
      - C.L.A.S.H. withdrawal, recovery, anchor, and Recon Phase 0 state
      - current waypoint type / behaviour / combat mode / speed / position

    This is a hosted-test instrument, not release doctrine.
*/

ITW_CLASH_Diag_fnc_Log = {
    params ["_event",["_payload",[]]];
    diag_log format ["CLASH DIAG | %1 | %2",_event,_payload];
};

ITW_CLASH_Diag_fnc_GroupId = {
    params ["_group"];
    if (isNull _group) exitWith {"<null>"};
    if (!isNil "ITW_CLASH_fnc_GroupId") exitWith {
        [_group] call ITW_CLASH_fnc_GroupId
    };
    str _group
};

// The group's own commander, else HAL's. Resolved into _hq at function scope:
// the exitWith calls this used to make inside `then` blocks only left those
// blocks, so every group, WEST included, was checked against ITW_CLASH_HALHQ.
ITW_CLASH_Diag_fnc_HQ = {
    params [["_group",grpNull]];
    private _hq = grpNull;
    if (!isNull _group) then {
        {
            private _candidate = missionNamespace getVariable [_x,grpNull];
            if (isNull _hq && {!isNull _candidate} && {side _group == side _candidate}) then {
                _hq = _candidate;
            };
        } forEach ["ITW_CLASH_BLUFORHQ","ITW_CLASH_HALHQ"];
        if (isNull _hq && {!isNil "ITW_CLASH_fnc_GetCommanderForGroup"}) then {
            private _resolved = [_group] call ITW_CLASH_fnc_GetCommanderForGroup;
            if (!isNil "_resolved" && {!isNull _resolved}) then {_hq = _resolved};
        };
    };
    if (isNull _hq) then {
        _hq = missionNamespace getVariable ["ITW_CLASH_HALHQ",grpNull];
    };
    _hq
};

ITW_CLASH_Diag_fnc_InHQList = {
    params ["_hq","_name","_group"];
    if (isNull _hq || {isNull _group}) exitWith {false};
    _group in (_hq getVariable [_name,[]])
};

ITW_CLASH_Diag_fnc_GroupIds = {
    params [["_groups",[]]];
    (_groups select {!isNull _x}) apply {[_x] call ITW_CLASH_Diag_fnc_GroupId}
};

ITW_CLASH_Diag_fnc_HALContactKnowledge = {
    params ["_otherUnit",["_observerGroup",grpNull]];

    private _hq = [_observerGroup] call ITW_CLASH_Diag_fnc_HQ;
    if (isNull _hq || {isNull _otherUnit}) exitWith {
        [["valid",false]]
    };

    private _otherVehicle = vehicle _otherUnit;
    private _otherGroup = group _otherUnit;
    private _hqLeader = leader _hq;
    private _knEnemies = _hq getVariable ["RydHQ_KnEnemies",[]];
    private _knEnemyGroups = _hq getVariable ["RydHQ_KnEnemiesG",[]];
    private _alwaysKnown = _hq getVariable ["RydHQ_AlwaysKnownU",[]];
    private _alwaysUnknown = _hq getVariable ["RydHQ_AlwaysUnKnownU",[]];

    [
        ["valid",true],
        ["targetGroup",if (isNull _otherGroup) then {"<no-group>"} else {[_otherGroup] call ITW_CLASH_Diag_fnc_GroupId}],
        ["targetVehicle",typeOf _otherVehicle],
        ["knEnemyUnit",_otherUnit in _knEnemies],
        ["knEnemyVehicle",_otherVehicle in _knEnemies],
        ["knEnemyGroup",!isNull _otherGroup && {_otherGroup in _knEnemyGroups}],
        ["hqLeaderKnowsAbout",if (isNull _hqLeader) then {-1} else {_hqLeader knowsAbout _otherUnit}],
        ["alwaysKnownUnit",_otherUnit in _alwaysKnown],
        ["alwaysKnownVehicle",_otherVehicle in _alwaysKnown],
        ["alwaysUnknownUnit",_otherUnit in _alwaysUnknown],
        ["alwaysUnknownVehicle",_otherVehicle in _alwaysUnknown],
        ["knEnemiesCount",count _knEnemies],
        ["knEnemyGroupsCount",count _knEnemyGroups]
    ]
};

ITW_CLASH_Diag_fnc_Waypoint = {
    params ["_group"];
    if (isNull _group) exitWith {[-1,"NULL","","","",[]]};

    private _wps = waypoints _group;
    private _idx = currentWaypoint _group;
    if (_wps isEqualTo [] || {_idx < 0} || {_idx >= count _wps}) exitWith {
        [_idx,"NONE","","","",[]]
    };

    private _wp = [_group,_idx];
    [
        _idx,
        waypointType _wp,
        waypointBehaviour _wp,
        waypointCombatMode _wp,
        waypointSpeed _wp,
        waypointPosition _wp
    ]
};

ITW_CLASH_Diag_fnc_AnchorObjectives = {
    params ["_group"];
    private _result = [];
    if (isNull _group || {isNil "ITW_CLASH_AnchorGroups"}) exitWith {_result};

    {
        private _key = _x;
        private _entry = ITW_CLASH_AnchorGroups getOrDefault [_key,[]];
        if (_entry isNotEqualTo [] && {count _entry > 0} && {
            (_entry#0) isEqualTo _group
        }) then {
            _result pushBack _key;
        };
    } forEach +(keys ITW_CLASH_AnchorGroups);
    _result
};

ITW_CLASH_Diag_fnc_Unit = {
    params ["_unit",["_other",objNull]];
    if (isNull _unit) exitWith {["<null>"]};

    private _assigned = assignedVehicle _unit;
    private _veh = vehicle _unit;
    private _knowledge = if (isNull _other) then {-1} else {_unit knowsAbout _other};
    private _targetKnowledge = [];
    if (!isNull _other && {_knowledge > 0}) then {
        _targetKnowledge = _unit targetKnowledge _other;
    };
    private _nearest = _unit findNearestEnemy _unit;

    [
        typeOf _unit,
        alive _unit,
        str (side _unit),
        captive _unit,
        captiveNum _unit,
        attackEnabled _unit,
        behaviour _unit,
        combatBehaviour _unit,
        unitCombatMode _unit,
        _unit checkAIFeature "TARGET",
        _unit checkAIFeature "AUTOTARGET",
        _unit checkAIFeature "MOVE",
        _unit checkAIFeature "FSM",
        _unit checkAIFeature "COVER",
        _unit checkAIFeature "SUPPRESSION",
        currentCommand _unit,
        getSuppression _unit,
        unitReady _unit,
        expectedDestination _unit,
        if (_veh isEqualTo _unit) then {"on-foot"} else {typeOf _veh},
        if (isNull _assigned) then {""} else {typeOf _assigned},
        _knowledge,
        _targetKnowledge,
        if (isNull _nearest) then {[]} else {
            [typeOf _nearest,[_nearest] call {
                params ["_n"];
                private _g = group _n;
                if (isNull _g) then {"<no-group>"} else {[_g] call ITW_CLASH_Diag_fnc_GroupId}
            },round (_unit distance2D _nearest)]
        }
    ]
};

ITW_CLASH_Diag_fnc_Group = {
    params ["_group"];
    if (isNull _group) exitWith {["<null>"]};

    private _hq = [_group] call ITW_CLASH_Diag_fnc_HQ;
    private _leader = leader _group;
    private _busyName = "Busy" + str _group;
    private _wp = [_group] call ITW_CLASH_Diag_fnc_Waypoint;

    private _memberships = [];
    {
        _memberships pushBack [
            _x,
            [_hq,_x,_group] call ITW_CLASH_Diag_fnc_InHQList
        ];
    } forEach [
        "RydHQ_Friends",
        "RydHQ_Included",
        "RydHQ_AttackAv",
        "RydHQ_FlankAv",
        "RydHQ_CombatAv",
        "RydHQ_ReconAv",
        "RydHQ_ReconG",
        "RydHQ_FOG",
        "RydHQ_SnipersG",
        "RydHQ_SpecForG",
        "RydHQ_NoRecon",
        "RydHQ_NoAttack",
        "RydHQ_NoDef",
        "RydHQ_ROnly",
        "RydHQ_AOnly",
        "RydHQ_Garrison",
        "RydHQ_DefSpot",
        "RydHQ_RecDefSpot",
        "RydHQ_DefRes",
        "RydHQ_Exhausted"
    ];

    [
        [_group] call ITW_CLASH_Diag_fnc_GroupId,
        str (side _group),
        groupOwner _group,
        {alive _x} count units _group,
        count units _group,
        _group getVariable ["ITW_CLASH_Managed",false],
        _group getVariable ["ITW_CLASH_AssignedObjective",-1],
        _group getVariable ["ITW_ObjIdx",-1],
        [_group] call ITW_CLASH_Diag_fnc_AnchorObjectives,
        _group getVariable ["ITW_CLASH_Withdrawing",false],
        _group getVariable ["ITW_CLASH_GroundMEDEVAC_State",""],
        _group getVariable ["ITW_CLASH_CASEVAC_State",""],
        _group getVariable ["ITW_CLASH_ReconPhase0Active",false],
        _group getVariable ["ITW_CLASH_ReconPhase0Mode",""],
        _group getVariable ["ITW_CLASH_ReconSOF",false],
        _group getVariable ["ITW_CLASH_ReconSOFFamily",""],
        _group getVariable ["ITW_CLASH_ReconSOFLatched",false],
        _group getVariable ["Defending",false],
        _group getVariable [_busyName,false],
        _group getVariable ["Unable",false],
        attackEnabled _group,
        combatMode _group,
        formation _group,
        _wp,
        if (isNull _leader) then {["<no-leader>"]} else {[_leader] call ITW_CLASH_Diag_fnc_Unit},
        _memberships
    ]
};

/*
    Takes the commander to describe. Defaulting to fnc_HQ is why every run so
    far logged one side: hq-state sampled whichever commander fnc_HQ resolved
    to and the other was simply invisible, so a run where one side defended for
    88 straight samples said nothing at all about what the other was doing.
    fnc_HQCycle beside it always looped both; this now matches.
*/
ITW_CLASH_Diag_fnc_HQSnapshot = {
    params [["_hq",grpNull]];
    if (isNull _hq) then {_hq = call ITW_CLASH_Diag_fnc_HQ};
    if (isNull _hq) exitWith {["<no-hal-hq>"]};

    [
        [_hq] call ITW_CLASH_Diag_fnc_GroupId,
        _hq getVariable ["RydHQ_Order",""],
        _hq getVariable ["RydHQ_LastE",-1],
        _hq getVariable ["RydHQ_ReconStage",-1],
        _hq getVariable ["RydHQ_ReconStage2",-1],
        _hq getVariable ["RydHQ_ReconDone",false],
        _hq getVariable ["RydHQ_DefDone",false],
        count (_hq getVariable ["RydHQ_KnEnemies",[]]),
        [_hq getVariable ["RydHQ_KnEnemiesG",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        count (_hq getVariable ["RydHQ_KnEnPos",[]]),
        [_hq getVariable ["RydHQ_Friends",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_Included",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_AttackAv",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_FlankAv",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_CombatAv",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_ReconAv",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_ReconG",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_SpecForG",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_NoRecon",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_NoAttack",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_NoDef",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_ROnly",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_Garrison",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_DefSpot",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_RecDefSpot",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_DefRes",[]]] call ITW_CLASH_Diag_fnc_GroupIds,
        [_hq getVariable ["RydHQ_Exhausted",[]]] call ITW_CLASH_Diag_fnc_GroupIds
    ]
};

// One line per commander per HAL cycle. HAL pauses between cycles for
// (friends x 5 s) + a reflex/comm-delay term (HAC_fnc2.sqf:1097), so the
// measured gap between cycles is what bounds how fast a commander can react.
ITW_CLASH_Diag_fnc_HQCycle = {
    params ["_hq"];
    if (isNull _hq) exitWith {};
    private _cycle = _hq getVariable ["RydHQ_Cyclecount",0];
    if (_cycle == (_hq getVariable ["ITW_CLASH_DiagLastCycle",-1])) exitWith {};
    private _lastAt = _hq getVariable ["ITW_CLASH_DiagLastCycleAt",-1];
    _hq setVariable ["ITW_CLASH_DiagLastCycle",_cycle];
    _hq setVariable ["ITW_CLASH_DiagLastCycleAt",time];
    ["hq-cycle",[
        [_hq] call ITW_CLASH_Diag_fnc_GroupId,
        str side _hq,
        _cycle,
        if (_lastAt < 0) then {-1} else {round (time - _lastAt)},
        _hq getVariable ["RydHQ_myDelay",-1],
        count (_hq getVariable ["RydHQ_Friends",[]]),
        count (_hq getVariable ["RydHQ_KnEnemiesG",[]]),
        _hq getVariable ["RydHQ_Order",""]
    ]] call ITW_CLASH_Diag_fnc_Log;
};

ITW_CLASH_Diag_fnc_ContactSide = {
    params ["_group","_unit","_otherUnit"];
    if (isNull _group || {isNull _unit} || {isNull _otherUnit}) exitWith {["invalid"]};

    private _hq = [_group] call ITW_CLASH_Diag_fnc_HQ;
    private _leader = leader _group;
    private _nearestLeader = if (isNull _leader) then {objNull} else {
        _leader findNearestEnemy _leader
    };
    private _otherVehicle = vehicle _otherUnit;
    private _targets = _group targets [];
    private _busyName = "Busy" + str _group;

    [
        [_group] call ITW_CLASH_Diag_fnc_GroupId,
        str (side _group),
        attackEnabled _group,
        combatMode _group,
        _group getVariable ["Defending",false],
        _group getVariable [_busyName,false],
        _group getVariable ["Unable",false],
        _group getVariable ["ITW_CLASH_Withdrawing",false],
        _group getVariable ["ITW_CLASH_GroundMEDEVAC_State",""],
        _group getVariable ["ITW_CLASH_CASEVAC_State",""],
        _group getVariable ["ITW_CLASH_ReconPhase0Active",false],
        _group getVariable ["ITW_CLASH_ReconPhase0Mode",""],
        _group getVariable ["ITW_CLASH_ReconSOFFamily",""],
        [_group] call ITW_CLASH_Diag_fnc_AnchorObjectives,
        [_group] call ITW_CLASH_Diag_fnc_Waypoint,
        _group knowsAbout _otherUnit,
        _unit knowsAbout _otherUnit,
        count _targets,
        _otherVehicle in _targets,
        if (isNull _nearestLeader) then {[]} else {
            [
                typeOf _nearestLeader,
                [group _nearestLeader] call ITW_CLASH_Diag_fnc_GroupId,
                round (_leader distance2D _nearestLeader)
            ]
        },
        [_unit,_otherUnit] call ITW_CLASH_Diag_fnc_Unit,
        [_otherUnit,_group] call ITW_CLASH_Diag_fnc_HALContactKnowledge,
        [
            [_hq,"RydHQ_AttackAv",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_CombatAv",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_ReconAv",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_SpecForG",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_NoRecon",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_NoAttack",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_DefSpot",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_RecDefSpot",_group] call ITW_CLASH_Diag_fnc_InHQList,
            [_hq,"RydHQ_Exhausted",_group] call ITW_CLASH_Diag_fnc_InHQList
        ]
    ]
};

ITW_CLASH_Diag_fnc_ContactReasons = {
    params ["_group","_unit","_otherUnit","_distance"];
    private _reasons = [];
    if (isNull _group || {isNull _unit} || {isNull _otherUnit}) exitWith {["invalid-contact"]};

    if !(attackEnabled _group) then {_reasons pushBack "group-attack-disabled"};
    if !(attackEnabled _unit) then {_reasons pushBack "unit-attack-disabled"};
    if !(_unit checkAIFeature "TARGET") then {_reasons pushBack "target-ai-disabled"};
    if !(_unit checkAIFeature "AUTOTARGET") then {_reasons pushBack "autotarget-ai-disabled"};
    if !(_unit checkAIFeature "MOVE") then {_reasons pushBack "move-ai-disabled"};
    if !(_unit checkAIFeature "FSM") then {_reasons pushBack "fsm-ai-disabled"};
    if ((combatMode _group) isEqualTo "BLUE") then {_reasons pushBack "combatmode-blue"};

    private _knowledge = _unit knowsAbout _otherUnit;
    private _groupKnowledge = _group knowsAbout _otherUnit;
    if (_distance <= 75 && {_knowledge < 0.05}) then {
        _reasons pushBack "close-but-no-unit-knowledge";
    };
    if (_distance <= 75 && {_groupKnowledge < 0.05}) then {
        _reasons pushBack "close-but-no-group-knowledge";
    };
    if (_distance <= 75 && {isNull (_unit findNearestEnemy _unit)}) then {
        _reasons pushBack "close-but-findnearestenemy-null";
    };

    if (_distance <= 75 && {_groupKnowledge < 0.05}) then {
        private _hq = [_group] call ITW_CLASH_Diag_fnc_HQ;
        if (!isNull _hq) then {
            private _otherVehicle = vehicle _otherUnit;
            private _otherGroup = group _otherUnit;
            private _knEnemies = _hq getVariable ["RydHQ_KnEnemies",[]];
            private _knEnemyGroups = _hq getVariable ["RydHQ_KnEnemiesG",[]];
            private _halKnows = (_otherUnit in _knEnemies)
                || {_otherVehicle in _knEnemies}
                || {!isNull _otherGroup && {_otherGroup in _knEnemyGroups}};
            if (_halKnows) then {
                _reasons pushBack "hal-hq-knows-but-group-does-not";
            } else {
                _reasons pushBack "hal-hq-also-unaware";
            };
        };
    };

    if (captive _unit) then {_reasons pushBack "unit-captive"};
    if (captive _otherUnit) then {_reasons pushBack "enemy-captive"};
    _reasons
};

ITW_CLASH_Diag_fnc_DumpGroup = {
    params ["_group"];
    if (isNull _group) exitWith {false};
    ["manual-group",[_group] call ITW_CLASH_Diag_fnc_Group] call ITW_CLASH_Diag_fnc_Log;
    true
};

ITW_CLASH_Diag_fnc_DumpAll = {
    ["manual-hq",call ITW_CLASH_Diag_fnc_HQSnapshot] call ITW_CLASH_Diag_fnc_Log;
    {
        if (!isNull _x && {{alive _x} count units _x > 0}) then {
            ["manual-group",[_x] call ITW_CLASH_Diag_fnc_Group] call ITW_CLASH_Diag_fnc_Log;
        };
    } forEach allGroups;
    true
};

/*
    v5. One line per destroyed AI vehicle (docs/PROSECUTE_DESIGN.md, section 8).

    Hark, 2026-12-04, on vehicles that "hail mary themselves into the front
    lines": nothing in the logs said where a vehicle was when it died, what
    killed it or from how far, so five explanations fitted the deaths equally
    well: RED hunting, HAL's 500 m and 250 m attack waypoints, capture orders
    into towns, the route to the attack point, or plain attrition. This line
    separates them:

      [class, side, group, position, crew alive,
       killer class, killer side, killer distance,
       waypoint index, waypoint type, waypoint combat mode, group combat mode,
       distance to that waypoint,
       Busy, capturing, defending, withdrawing, distance to HAL's attack target,
       inside the commander's front, distance to the front's centre,
       distance to the nearest active objective, speed]

    -1 is "unknown". A vehicle whose crew bailed out or died first has no group
    and logs "<no-crew>". Player-crewed vehicles are left out.
*/
ITW_CLASH_CombatDiagnosticsVehicleDeaths = missionNamespace getVariable [
    "ITW_CLASH_CombatDiagnosticsVehicleDeaths",true
];

ITW_CLASH_Diag_fnc_VehicleDeath = {
    params ["_killed","_killer","_instigator"];
    if (isNull _killed || {!(_killed isKindOf "LandVehicle" || {_killed isKindOf "Air"} || {_killed isKindOf "Ship"})}) exitWith {false};

    private _group = grpNull;
    {
        if (!isNull group _x) exitWith {_group = group _x};
    } forEach (crew _killed);
    if (!isNull _group && {((units _group) findIf {isPlayer _x}) >= 0}) exitWith {false};

    private _pos = getPosATL _killed;
    private _shooter = if (isNull _instigator) then {effectiveCommander _killer} else {_instigator};
    private _shooterVehicle = vehicle _shooter;
    private _killerInfo = if (isNull _shooter || {_shooterVehicle isEqualTo _killed}) then {
        ["<none>","",-1]
    } else {
        [typeOf _shooterVehicle,str side group _shooter,round (_shooterVehicle distance _killed)]
    };

    private _wp = [_group] call ITW_CLASH_Diag_fnc_Waypoint;
    private _wpPos = _wp#5;
    private _gid = str _group;
    private _target = if (isNull _group) then {objNull} else {_group getVariable ["RydHQ_WaitingTarget",objNull]};
    private _order = if (isNull _group) then {[false,false,false,false]} else {[
        _group getVariable ["Busy" + _gid,false],
        _group getVariable ["Capt" + _gid,false],
        _group getVariable ["Defending",false],
        _group getVariable ["ITW_CLASH_Withdrawing",false]
    ]};

    private _hq = [_group] call ITW_CLASH_Diag_fnc_HQ;
    private _front = if (isNull _hq) then {locationNull} else {_hq getVariable ["RydHQ_Front",locationNull]};

    private _objective = -1;
    if (!isNil "ITW_CLASH_Generation_fnc_ActiveObjectiveIds" && {!isNil "ITW_Objectives"}) then {
        {
            if (_x < 0 || {_x >= count ITW_Objectives}) then {continue};
            private _d = round (_pos distance2D ((ITW_Objectives#_x)#ITW_OBJ_POS));
            if (_objective < 0 || {_d < _objective}) then {_objective = _d};
        } forEach (call ITW_CLASH_Generation_fnc_ActiveObjectiveIds);
    };

    ["vehicle-death",[
        typeOf _killed,
        if (isNull _group) then {""} else {str side _group},
        if (isNull _group) then {"<no-crew>"} else {[_group] call ITW_CLASH_Diag_fnc_GroupId},
        [round (_pos#0),round (_pos#1)],
        {alive _x} count crew _killed
    ] + _killerInfo + [
        _wp#0,_wp#1,_wp#3,
        if (isNull _group) then {""} else {combatMode _group},
        if (_wpPos isEqualTo []) then {-1} else {round (_pos distance2D _wpPos)}
    ] + _order + [
        if (isNull _target || {!alive _target}) then {-1} else {round (_pos distance2D _target)},
        !isNull _front && {_pos in _front},
        if (isNull _front) then {-1} else {round (_pos distance2D (locationPosition _front))},
        _objective,
        round (speed _killed)
    ]] call ITW_CLASH_Diag_fnc_Log;
    true
};

if (ITW_CLASH_CombatDiagnosticsVehicleDeaths) then {
    addMissionEventHandler ["EntityKilled",{
        if (ITW_CLASH_CombatDiagnosticsEnabled) then {_this call ITW_CLASH_Diag_fnc_VehicleDeath};
    }];
};

[] spawn {
    scriptName "ITW_CLASH_CombatDiagnostics";
    private _lastHQ = -1e10;
    waitUntil {
        sleep 0.25;
        (missionNamespace getVariable ["ITW_CLASH_HALReady",false])
        || {missionNamespace getVariable ["ITW_GameOver",false]}
    };

    if !(missionNamespace getVariable ["ITW_CLASH_HALReady",false]) exitWith {
        ITW_CLASH_CombatDiagnosticsStarted = false;
        diag_log "CLASH BOOT | combat-diagnostics-deferred | HAL not ready";
    };

    diag_log format [
        "CLASH BOOT | combat-diagnostics-ready | version=%1 observerOnly=true poll=%2 contactRadius=%3 pairCooldown=%4 hqInterval=%5 detectionIndependent=true halContactCorrelation=true hqCycle=both-commanders vehicleDeathLog=%6",
        ITW_CLASH_CombatDiagnosticsVersion,
        ITW_CLASH_CombatDiagnosticsPollInterval,
        ITW_CLASH_CombatDiagnosticsContactRadius,
        ITW_CLASH_CombatDiagnosticsPairCooldown,
        ITW_CLASH_CombatDiagnosticsHQInterval,
        ITW_CLASH_CombatDiagnosticsVehicleDeaths
    ];

    while {isNil "ITW_GameOver" || {!ITW_GameOver}} do {
        sleep ITW_CLASH_CombatDiagnosticsPollInterval;
        if (!ITW_CLASH_CombatDiagnosticsEnabled) then {continue};

        {
            [missionNamespace getVariable [_x,grpNull]] call ITW_CLASH_Diag_fnc_HQCycle;
        } forEach ["ITW_CLASH_HALHQ","ITW_CLASH_BLUFORHQ"];

        if (time - _lastHQ >= ITW_CLASH_CombatDiagnosticsHQInterval) then {
            _lastHQ = time;
            {
                private _hq = missionNamespace getVariable [_x,grpNull];
                if (!isNull _hq) then {
                    ["hq-state",[_hq] call ITW_CLASH_Diag_fnc_HQSnapshot] call ITW_CLASH_Diag_fnc_Log;
                };
            } forEach ["ITW_CLASH_HALHQ","ITW_CLASH_BLUFORHQ"];
        };

        private _groups = allGroups select {
            !isNull _x && {{alive _x} count units _x > 0} && {side _x != civilian}
        };
        {
            private _group = _x;
            private _snapshot = [_group] call ITW_CLASH_Diag_fnc_Group;
            private _key = str _group;
            private _signature = str _snapshot;
            private _previous = ITW_CLASH_CombatDiagnosticsGroupSignatures getOrDefault [_key,""];
            if !(_signature isEqualTo _previous) then {
                ITW_CLASH_CombatDiagnosticsGroupSignatures set [_key,_signature];
                ["group-state",_snapshot] call ITW_CLASH_Diag_fnc_Log;
            };
        } forEach _groups;

        private _countGroups = count _groups;
        for "_i" from 0 to (_countGroups - 2) do {
            private _a = _groups#_i;
            private _sideA = side _a;
            private _aUnits = (units _a) select {alive _x};
            if (_aUnits isEqualTo []) then {continue};

            for "_j" from (_i + 1) to (_countGroups - 1) do {
                private _b = _groups#_j;
                private _sideB = side _b;
                if ((_sideA getFriend _sideB) >= 0.6) then {continue};

                private _bUnits = (units _b) select {alive _x};
                if (_bUnits isEqualTo []) then {continue};

                private _bestDistance = 1e10;
                private _bestA = objNull;
                private _bestB = objNull;
                {
                    private _ua = _x;
                    {
                        private _ub = _x;
                        private _d = _ua distance2D _ub;
                        if (_d < _bestDistance) then {
                            _bestDistance = _d;
                            _bestA = _ua;
                            _bestB = _ub;
                        };
                    } forEach _bUnits;
                } forEach _aUnits;

                if (_bestDistance > ITW_CLASH_CombatDiagnosticsContactRadius) then {continue};

                private _pairNames = [str _a,str _b];
                _pairNames sort true;
                private _pairKey = _pairNames joinString "|";
                private _last = ITW_CLASH_CombatDiagnosticsPairLastLog getOrDefault [_pairKey,-1e10];
                if (time - _last < ITW_CLASH_CombatDiagnosticsPairCooldown) then {continue};
                ITW_CLASH_CombatDiagnosticsPairLastLog set [_pairKey,time];

                private _reasonsA = [_a,_bestA,_bestB,_bestDistance] call ITW_CLASH_Diag_fnc_ContactReasons;
                private _reasonsB = [_b,_bestB,_bestA,_bestDistance] call ITW_CLASH_Diag_fnc_ContactReasons;
                private _event = if (_reasonsA isNotEqualTo [] || {_reasonsB isNotEqualTo []}) then {
                    "contact-anomaly"
                } else {
                    "contact"
                };

                [_event,[
                    round _bestDistance,
                    _sideA getFriend _sideB,
                    typeOf _bestA,
                    typeOf _bestB,
                    _reasonsA,
                    _reasonsB,
                    [_a,_bestA,_bestB] call ITW_CLASH_Diag_fnc_ContactSide,
                    [_b,_bestB,_bestA] call ITW_CLASH_Diag_fnc_ContactSide,
                    [
                        (call ITW_CLASH_Diag_fnc_HQ) getVariable ["RydHQ_ReconStage",-1],
                        (call ITW_CLASH_Diag_fnc_HQ) getVariable ["RydHQ_ReconStage2",-1],
                        (call ITW_CLASH_Diag_fnc_HQ) getVariable ["RydHQ_ReconDone",false],
                        (call ITW_CLASH_Diag_fnc_HQ) getVariable ["RydHQ_LastE",-1]
                    ]
                ]] call ITW_CLASH_Diag_fnc_Log;
            };
        };
    };

    ITW_CLASH_CombatDiagnosticsStarted = false;
    diag_log "CLASH BOOT | combat-diagnostics-stopped";
};

true