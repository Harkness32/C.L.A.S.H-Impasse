#include "defines.hpp"

if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_CommanderParityStarted",false]) exitWith {
    missionNamespace getVariable ["ITW_CLASH_CommanderParityReady",false]
};

ITW_CLASH_CommanderParityStarted = true;
ITW_CLASH_CommanderParityReady = false;
ITW_CLASH_CommanderParityVersion = 5;
ITW_CLASH_CommanderParity_AnchorReady = false;

/*
    C.L.A.S.H. Commander Parity

    Single authority layer for unavoidable Commander A/B compatibility
    adaptation. HAL exposes the two commanders through separate global
    projections, but domain behavior remains shared and side-aware in its own
    source.

    Rule:
      - shared behavior belongs in the shared behavior file;
      - ordinary side-aware behavior is allowed in domain source;
      - unavoidable A/B commander resolution and HAL-array projection belongs here;
      - never create behavior-specific Commander A/B or BLUFOR patch files;
      - player groups are the intentional exclusion where AI-only doctrine is
        being mirrored.

    Current parity sections:
      1. Commander resolution and durable HAL-array projection.
      2. Objective anchors / six-man point defense for Commander B.

    Future parity corrections must extend this file rather than introducing
    behavior-specific side-fix files.
*/

ITW_CLASH_CommanderParity_fnc_Log = {
    params ["_event",["_payload",[]]];
    if (!isNil "ITW_CLASH_fnc_Log") then {
        ["commander-parity-" + _event,_payload] call ITW_CLASH_fnc_Log;
    } else {
        diag_log format ["CLASH COMMANDER PARITY | %1 | %2",_event,_payload];
    };
};

ITW_CLASH_CommanderParity_fnc_IsPlayerGroup = {
    params ["_group"];
    if (isNull _group) exitWith {false};
    ((units _group) findIf {isPlayer _x}) >= 0
};

ITW_CLASH_CommanderParity_fnc_GetCommanderForSide = {
    params ["_side"];
    private _hq = grpNull;
    if (!isNil "ITW_CLASH_fnc_GetCommanderForSide") then {
        _hq = [_side] call ITW_CLASH_fnc_GetCommanderForSide;
    };
    if (isNull _hq && {!isNil "ITW_PlayerSide" && {_side == ITW_PlayerSide}}) then {
        _hq = missionNamespace getVariable ["ITW_CLASH_BLUFORHQ",grpNull];
    };
    if (isNull _hq && {!isNil "ITW_EnemySide" && {_side == ITW_EnemySide}}) then {
        _hq = missionNamespace getVariable ["ITW_CLASH_HALHQ",grpNull];
    };
    _hq
};

ITW_CLASH_CommanderParity_fnc_GetCommanderForGroup = {
    params ["_group"];
    if (isNull _group) exitWith {grpNull};
    [side _group] call ITW_CLASH_CommanderParity_fnc_GetCommanderForSide
};

ITW_CLASH_CommanderParity_fnc_GlobalPrefixForSide = {
    params ["_side"];
    if (!isNil "ITW_PlayerSide" && {_side == ITW_PlayerSide}) exitWith {"RydHQB_"};
    if (!isNil "ITW_EnemySide" && {_side == ITW_EnemySide}) exitWith {"RydHQ_"};
    ""
};

/*
    Commander A/B projection API.

    Domain systems decide WHAT behavior they need. This layer owns HOW that
    behavior is projected into HAL A vs HAL B globals so SitRep cannot erase it.
*/
ITW_CLASH_CommanderParity_fnc_SetConstraintMembership = {
    params ["_group",["_suffixes",[]],["_enabled",true]];
    if (isNull _group || {_suffixes isEqualTo []}) exitWith {false};

    private _side = side _group;
    private _hq = [_side] call ITW_CLASH_CommanderParity_fnc_GetCommanderForSide;
    private _prefix = [_side] call ITW_CLASH_CommanderParity_fnc_GlobalPrefixForSide;
    if (isNull _hq || {_prefix isEqualTo ""}) exitWith {false};

    {
        private _suffix = _x;
        private _hqName = "RydHQ_" + _suffix;
        private _globalName = _prefix + _suffix;
        private _hqList = +(_hq getVariable [_hqName,[]]);
        private _global = +(missionNamespace getVariable [_globalName,_hqList]);

        if (_enabled) then {
            _hqList pushBackUnique _group;
            _global pushBackUnique _group;
        } else {
            _hqList = _hqList - [_group];
            _global = _global - [_group];
        };

        _hq setVariable [_hqName,_hqList];
        missionNamespace setVariable [_globalName,_global];
    } forEach _suffixes;
    true
};

/*
    v5. The same projection for a single value (a flag, a ratio, an object):
    the commander's variable and the side's global together, so SitRep's
    rewrite keeps it. Without a commander or a side it writes nothing.
*/
ITW_CLASH_CommanderParity_fnc_SetValue = {
    params ["_hq","_suffix","_value"];
    if (isNull _hq) exitWith {false};
    private _prefix = [side _hq] call ITW_CLASH_CommanderParity_fnc_GlobalPrefixForSide;
    if (_prefix isEqualTo "") exitWith {false};
    _hq setVariable ["RydHQ_" + _suffix,_value];
    missionNamespace setVariable [_prefix + _suffix,_value];
    true
};

/*
    v5. HQSitRepB guards RydHQB_RCAS and RydHQB_RCAP with isNil checks on
    RydHQB_RCASB and RydHQB_RCAPB (HQSitRepB.sqf:454,456), names nothing ever
    defines, so it empties both lists every cycle and BLUFOR's bought CAS
    never stays HAL's CAS. Defining the two names lets the real lists stand.
*/
if (isNil "RydHQB_RCASB") then {RydHQB_RCASB = true};
if (isNil "RydHQB_RCAPB") then {RydHQB_RCAPB = true};
if (isNil "RydHQB_RCAS") then {RydHQB_RCAS = []};
if (isNil "RydHQB_RCAP") then {RydHQB_RCAP = []};

ITW_CLASH_CommanderParity_fnc_ReconcileConstraintMembership = {
    params ["_side",["_suffixes",[]],["_previous",[]],["_current",[]]];
    if (_suffixes isEqualTo []) exitWith {false};

    private _hq = [_side] call ITW_CLASH_CommanderParity_fnc_GetCommanderForSide;
    private _prefix = [_side] call ITW_CLASH_CommanderParity_fnc_GlobalPrefixForSide;
    if (isNull _hq || {_prefix isEqualTo ""}) exitWith {false};

    {
        private _suffix = _x;
        private _hqName = "RydHQ_" + _suffix;
        private _members = +(_hq getVariable [_hqName,[]]);
        _members = _members - _previous;
        {_members pushBackUnique _x} forEach _current;

        _hq setVariable [_hqName,_members];
        missionNamespace setVariable [_prefix + _suffix,+_members];
    } forEach _suffixes;
    true
};

/*
    Taking a squad back from HAL's garrison.

    When an objective is taken and has no garrison within RydHQ_ObjRadius2,
    HAL picks the nearest free infantry group, sets its Busy flag by hand and
    adds it to RydHQ_Garrison (HQReset.sqf:239-307). Three things follow from
    that pick, and each one has to be undone for the squad to be usable again.

      1. The list has two names. Every SitRep does
             _HQ setVariable ["RydHQ_Garrison",RydHQB_Garrison]
         (HQSitRepB.sqf:319, HQSitRep.sqf:319 for Commander A), and HQReset
         pushes onto the array it reads back from the HQ, which is that same
         array. Removing the squad from the HQ's copy alone lasts until the
         next SitRep: G37 and G40 were "removed" 14 and 10 times on
         2026-10-10, every 2.5 minutes. The removal here writes both names,
         and writes ONE array to both, so HAL's next pick still lands in the
         list SitRep reads.

      2. The Garrisoned flags go back to their defaults.

      3. Busy has no owner. No order thread set it, nothing in HAL clears it
         (HQReset.sqf:304 is the only write), and while it is set HAL will not
         task the squad, Garrison.sqf will not place it (lines 34 and 255 both
         require not Busy), HAL_GoDef exits on entry (GoDef.sqf:31) and
         HAL_GoRest sets Break and waits for a reader that does not exist
         (GoRest.sqf:76-79).

    Busy is not cleared on sight. A garrison member can be running a real
    order, so HAL's own cancel is tried first: Break is set and given
    ITW_CLASH_GarrisonBusyProbeWait seconds. An order that owns Busy reads
    Break inside one RYD_Wait interval and releases Busy itself. Only when
    Break sits unread for the whole wait, with Busy unchanged and no rest
    started, is Busy cleared by hand, and Break with it.
*/
ITW_CLASH_GarrisonBusyProbeWait = missionNamespace getVariable [
    "ITW_CLASH_GarrisonBusyProbeWait",20
];

/*
    A squad in a lift is never probed. Break inside a cargo loop does not end
    the order, it strands the helicopter (see Anchor_fnc_IsHALCommitted, whose
    last four tests these are).
*/
ITW_CLASH_CommanderParity_fnc_IsInLift = {
    params ["_group"];
    if (isNull _group) exitWith {false};
    _group getVariable ["CargoChosen",false]
    || {_group getVariable ["CargoCheckPending" + str _group,false]}
    || {_group getVariable ["ITW_CLASH_TransportRetaskLock",false]}
    || {((units _group) findIf {alive _x && {vehicle _x != _x}}) >= 0}
};

ITW_CLASH_CommanderParity_fnc_ReleaseGarrison = {
    params ["_group",["_source","unknown"]];
    if (isNull _group) exitWith {false};

    private _side = side _group;
    private _hq = [_side] call ITW_CLASH_CommanderParity_fnc_GetCommanderForSide;
    private _prefix = [_side] call ITW_CLASH_CommanderParity_fnc_GlobalPrefixForSide;
    if (isNull _hq || {_prefix isEqualTo ""}) exitWith {false};

    private _globalName = _prefix + "Garrison";
    private _hqList = _hq getVariable ["RydHQ_Garrison",[]];
    private _global = missionNamespace getVariable [_globalName,[]];
    if !(_group in _hqList || {_group in _global}) exitWith {false};

    // Both names, one array. The union keeps a pick HAL pushed onto an HQ copy
    // that some earlier writer had already split from the global.
    private _kept = (_global + _hqList) - [_group];
    _kept = _kept arrayIntersect _kept;
    _hq setVariable ["RydHQ_Garrison",_kept];
    missionNamespace setVariable [_globalName,_kept];

    _group setVariable ["Garrisoned" + str _group,false];
    _group setVariable ["NOGarrisoned" + str _group,false];

    private _busy = _group getVariable ["Busy" + str _group,false];
    if (_busy) then {
        _group setVariable ["ITW_CLASH_GarrisonBusyOrphan",true];
    };

    ["garrison-released",[
        [_group] call ITW_CLASH_fnc_GroupId,
        _source,
        _busy,
        count _kept
    ]] call ITW_CLASH_CommanderParity_fnc_Log;
    true
};

/*
    Returns "probing" while a released garrison squad still carries the Busy
    it was picked with, "lifting" when that squad is in a lift and so is left
    alone, and "none" otherwise. Safe to call on every pass: one probe runs at
    a time, and a probe that finds a reader leaves the mark for the next call.
*/
ITW_CLASH_CommanderParity_fnc_SettleGarrisonBusy = {
    params ["_group",["_source","unknown"]];
    if (isNull _group) exitWith {"none"};
    if !(_group getVariable ["ITW_CLASH_GarrisonBusyOrphan",false]) exitWith {"none"};

    private _busyVar = "Busy" + str _group;
    private _restVar = "Resting" + str _group;
    // Busy gone: an order released it. Resting: a rest order has taken it.
    // Either way it is no longer the garrison's.
    if (
        !(_group getVariable [_busyVar,false])
        || {_group getVariable [_restVar,false]}
    ) exitWith {
        _group setVariable ["ITW_CLASH_GarrisonBusyOrphan",nil];
        "none"
    };
    if (_group getVariable ["ITW_CLASH_GarrisonBusyProbe",false]) exitWith {"probing"};
    if ([_group] call ITW_CLASH_CommanderParity_fnc_IsInLift) exitWith {"lifting"};

    _group setVariable ["ITW_CLASH_GarrisonBusyProbe",true];
    [_group,_source,_busyVar,_restVar] spawn {
        params ["_group","_source","_busyVar","_restVar"];
        if (isNull _group) exitWith {};

        _group setVariable ["Break",true];
        private _began = time;
        private _deadline = time + ITW_CLASH_GarrisonBusyProbeWait;
        private _read = false;
        waitUntil {
            sleep 1;
            if (!isNull _group && {!(_group getVariable ["Break",false])}) then {
                _read = true;
            };
            isNull _group
            || {_read}
            || {!(_group getVariable [_busyVar,false])}
            || {_group getVariable [_restVar,false]}
            || {time >= _deadline}
        };
        if (isNull _group) exitWith {};
        _group setVariable ["ITW_CLASH_GarrisonBusyProbe",nil];

        private _busy = _group getVariable [_busyVar,false];
        private _resting = _group getVariable [_restVar,false];
        if (_read || {!_busy} || {_resting}) exitWith {
            // Something answered. The mark stays only if Busy is still set and
            // no rest has begun, so the next call probes again.
            if (!_busy || {_resting}) then {
                _group setVariable ["ITW_CLASH_GarrisonBusyOrphan",nil];
            };
            ["garrison-busy-owned",[
                [_group] call ITW_CLASH_fnc_GroupId,
                _source,_read,_busy,_resting,
                round (time - _began)
            ]] call ITW_CLASH_CommanderParity_fnc_Log;
        };

        _group setVariable [_busyVar,false];
        _group setVariable ["Break",false];
        _group setVariable ["ITW_CLASH_GarrisonBusyOrphan",nil];
        ["garrison-busy-released",[
            [_group] call ITW_CLASH_fnc_GroupId,
            _source,
            round (time - _began)
        ]] call ITW_CLASH_CommanderParity_fnc_Log;
    };
    "probing"
};

ITW_CLASH_CommanderParity_AnchorGroups = createHashMap;
ITW_CLASH_CommanderParity_AnchorRefills = createHashMap;
ITW_CLASH_CommanderParity_AnchorPreviousConstraints = [];
ITW_CLASH_CommanderParity_AnchorLastSignature = "";

ITW_CLASH_CommanderParity_Anchor_fnc_Log = {
    params ["_event",["_payload",[]]];
    ["anchor-" + _event,_payload] call ITW_CLASH_CommanderParity_fnc_Log;
};

ITW_CLASH_CommanderParity_Anchor_fnc_HeldObjectives = {
    if (
        isNil "ITW_PlayerSide"
        || {isNil "ITW_ObjContestedOwnerIsFriendly"}
        || {isNil "ITW_CLASH_fnc_GetActiveObjectives"}
    ) exitWith {[]};

    (call ITW_CLASH_fnc_GetActiveObjectives) select {
        [_x#0] call ITW_ObjContestedOwnerIsFriendly
    }
};

/*
    Is HAL using this squad right now?

    The anchor takes a squad by setting Break and then issuing HAL_GoDef. That
    is safe on an idle squad and destructive on one HAL has just tasked,
    because Break does not abort an order that is in its cargo loop. The loop
    reads Break as "leave the loop after this pass" (GoRecon.sqf:320,
    GoAttInf.sqf:270, GoCapture.sqf:283), resets _alive two lines later, and
    still spawns HAL_SCargo in that same pass. The order then marches on foot
    while SCargo finishes the pickup alone, and nobody is left to give the
    carrier its outbound waypoint.

    Run of 2026-10-10 20:53, both stuck helicopters:
      G30  promoted 20:56:50, lift requested 20:56:55, embarked 20:57:41
      G34  promoted 20:57:43, lift requested 20:57:43, embarked 20:58:17
    and the one lift in that run with no promotion on it (G29) flew and
    dropped. HAL_GoDef exits at once on a Busy group (GoDef.sqf:31), so the
    promotion bought nothing for what it broke.

    Busy is HAL's own "an order is running" flag. The cargo flags cover a lift
    in progress, the retask lock covers the ride, and the last test covers a
    squad that is physically aboard something.
*/
ITW_CLASH_CommanderParity_Anchor_fnc_IsHALCommitted = {
    params ["_group"];
    if (isNull _group) exitWith {false};
    _group getVariable ["Busy" + str _group,false]
    || {_group getVariable ["CargoChosen",false]}
    || {_group getVariable ["CargoCheckPending" + str _group,false]}
    || {_group getVariable ["ITW_CLASH_TransportRetaskLock",false]}
    || {((units _group) findIf {alive _x && {vehicle _x != _x}}) >= 0}
};

ITW_CLASH_CommanderParity_Anchor_fnc_IsEligible = {
    params ["_group","_objectiveIndex"];
    if (isNull _group || {isNil "ITW_PlayerSide"}) exitWith {false};
    if (side _group != ITW_PlayerSide) exitWith {false};
    if !(_group getVariable ["ITW_CLASH_DualHALManaged",false]) exitWith {false};
    if ([_group] call ITW_CLASH_CommanderParity_fnc_IsPlayerGroup) exitWith {false};
    if (_group getVariable ["ITW_CLASH_Withdrawing",false]) exitWith {false};
    if ((_group getVariable ["ITW_CLASH_CASEVAC_State",""]) isNotEqualTo "") exitWith {false};
    if ((_group getVariable ["ITW_CLASH_GroundMEDEVAC_State",""]) isNotEqualTo "") exitWith {false};
    if (!isNil "ITW_CLASH_DualHAL_fnc_IsLifecycleReserved" && {
        [_group] call ITW_CLASH_DualHAL_fnc_IsLifecycleReserved
    }) exitWith {false};
    if (!isNil "ITW_CLASH_SOF_fnc_IsSOF" && {
        [_group] call ITW_CLASH_SOF_fnc_IsSOF
    }) exitWith {false};
    if (!isNil "ITW_CLASH_fnc_IsHALExhausted" && {
        [_group] call ITW_CLASH_fnc_IsHALExhausted
    }) exitWith {false};

    private _alive = (units _group) select {alive _x};
    if (_alive isEqualTo []) exitWith {false};
    // Point anchors are infantry formations, never vehicle crews.
    if ((_alive findIf {vehicle _x != _x}) >= 0) exitWith {false};
    if ((_alive findIf {!(_x isKindOf "CAManBase")}) >= 0) exitWith {false};

    private _affinity = _group getVariable [
        "ITW_CLASH_DualHALObjectiveAffinity",
        _group getVariable [
            "ITW_CLASH_AssignedObjective",
            VAR_GET_OBJ_IDX(_group)
        ]
    ];
    if (_affinity != _objectiveIndex) exitWith {false};

    private _otherAnchor = _group getVariable ["ITW_CLASH_AnchorObjective",-1];
    _otherAnchor in [-1,_objectiveIndex]
};

ITW_CLASH_CommanderParity_Anchor_fnc_Select = {
    params ["_objectiveIndex","_flag","_radius"];
    if (isNull _flag) exitWith {grpNull};

    private _groups = missionNamespace getVariable [
        "ITW_CLASH_DualHALBLUFORGroups",[]
    ];
    private _center = [
        _objectiveIndex,_flag
    ] call ITW_CLASH_fnc_GetObjectiveCenter;
    private _bestStrong = grpNull;
    private _bestStrongScore = 1e10;
    private _bestWeak = grpNull;
    private _bestWeakScore = 1e10;
    private _minimum = missionNamespace getVariable [
        "ITW_CLASH_MinAnchorSoldiers",6
    ];

    {
        private _group = _x;
        if !([_group,_objectiveIndex] call ITW_CLASH_CommanderParity_Anchor_fnc_IsEligible) then {
            continue
        };
        // Never take a squad out from under a HAL order or a lift. The
        // objective waits for a free squad or for the refill instead.
        if ([_group] call ITW_CLASH_CommanderParity_Anchor_fnc_IsHALCommitted) then {
            continue
        };

        private _aliveCount = [
            units _group
        ] call ITW_CLASH_fnc_CountConscious;
        if (_aliveCount <= 0) then {continue};

        private _insideCount = [
            units _group,_center,_radius
        ] call ITW_CLASH_fnc_CountConscious;
        private _distance = leader _group distance2D _flag;

        if (_aliveCount >= _minimum) then {
            private _score = if (_insideCount >= _minimum) then {
                _distance
            } else {
                100000 + _distance
            };
            if (_score < _bestStrongScore) then {
                _bestStrongScore = _score;
                _bestStrong = _group;
            };
        } else {
            private _score = (
                (_minimum - _aliveCount) * 100000
            ) + _distance - (_insideCount * 1000);
            if (_score < _bestWeakScore) then {
                _bestWeakScore = _score;
                _bestWeak = _group;
            };
        };
    } forEach +_groups;

    if (!isNull _bestStrong) exitWith {_bestStrong};
    _bestWeak
};

ITW_CLASH_CommanderParity_Anchor_fnc_Clear = {
    params ["_objectiveIndex",["_reason","cleared"]];
    private _key = str _objectiveIndex;
    private _entry = ITW_CLASH_CommanderParity_AnchorGroups getOrDefault [_key,[]];

    if (_entry isNotEqualTo []) then {
        private _group = _entry#0;
        if (!isNull _group) then {
            if (
                (_group getVariable ["ITW_CLASH_AnchorObjective",-1])
                == _objectiveIndex
            ) then {
                _group setVariable ["ITW_CLASH_AnchorObjective",nil];
            };
            _group setVariable ["ITW_CLASH_CommanderParity_AnchorObjective",nil];
            _group setVariable ["ITW_CLASH_CommanderParity_AnchorAssignedAt",nil];
            _group setVariable ["ITW_CLASH_CommanderParity_AnchorOrderPending",nil];

            /*
                Only unwind a squad that is still ours to unwind.

                An anchor that HAL has since tasked or lifted is released by
                bookkeeping alone. Deleting its waypoints here is what wiped
                G30's route two seconds after it was put in a helicopter, and
                clearing Break could cancel one another owner had just set.
            */
            if !([_group] call ITW_CLASH_CommanderParity_Anchor_fnc_IsHALCommitted) then {
                _group setVariable ["Defending",false];
                _group setVariable ["Break",false];

                if (!isNil "RYD_WPdel") then {
                    [_group] call RYD_WPdel;
                } else {
                    {deleteWaypoint _x} forEachReversed waypoints _group;
                };
            };
        };

        ["vacant",[
            _objectiveIndex,
            if (isNull _group) then {"<null>"} else {
                [_group] call ITW_CLASH_fnc_GroupId
            },
            _reason
        ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
    };

    ITW_CLASH_CommanderParity_AnchorGroups deleteAt _key;
    true
};

ITW_CLASH_CommanderParity_Anchor_fnc_ApplyConstraints = {
    if (isNil "ITW_PlayerSide") exitWith {false};

    private _hq = [ITW_PlayerSide] call
        ITW_CLASH_CommanderParity_fnc_GetCommanderForSide;
    if (isNull _hq) exitWith {false};

    private _anchors = [];
    {
        private _entry = ITW_CLASH_CommanderParity_AnchorGroups getOrDefault [_x,[]];
        if (_entry isNotEqualTo []) then {
            private _group = _entry#0;
            if (!isNull _group) then {_anchors pushBackUnique _group};
        };
    } forEach +(keys ITW_CLASH_CommanderParity_AnchorGroups);

    private _previous = +ITW_CLASH_CommanderParity_AnchorPreviousConstraints;
    private _noAttack = +(_hq getVariable ["RydHQ_NoAttack",[]]);
    private _noRecon = +(_hq getVariable ["RydHQ_NoRecon",[]]);
    _noAttack = _noAttack - _previous;
    _noRecon = _noRecon - _previous;
    {_noAttack pushBackUnique _x} forEach _anchors;
    {_noRecon pushBackUnique _x} forEach _anchors;

    _hq setVariable ["RydHQ_NoAttack",_noAttack];
    _hq setVariable ["RydHQ_NoRecon",_noRecon];
    RydHQB_NoAttack = +_noAttack;
    RydHQB_NoRecon = +_noRecon;
    ITW_CLASH_CommanderParity_AnchorPreviousConstraints = +_anchors;
    true
};

ITW_CLASH_CommanderParity_Anchor_fnc_Order = {
    params ["_group","_objectiveIndex","_flag","_radius"];
    if (
        isNull _group || {isNull _flag}
        || {isNil "HAL_GoDef"} || {isNil "RYD_Spawn"}
    ) exitWith {false};
    if (_group getVariable ["ITW_CLASH_CommanderParity_AnchorOrderPending",false]) exitWith {
        false
    };

    private _key = str _objectiveIndex;
    private _entry = ITW_CLASH_CommanderParity_AnchorGroups getOrDefault [_key,[]];
    if (_entry isEqualTo [] || {!((_entry#0) isEqualTo _group)}) exitWith {
        false
    };

    private _hq = [_group] call
        ITW_CLASH_CommanderParity_fnc_GetCommanderForGroup;
    if (isNull _hq) exitWith {false};

    private _center = [
        _objectiveIndex,_flag
    ] call ITW_CLASH_fnc_GetObjectiveCenter;
    private _safeRadius = 20 max (_radius - 35);
    private _target = [
        _center,10,_safeRadius,2,0,0.4,0,[],[_center,_center]
    ] call BIS_fnc_findSafePos;
    if (_target isEqualTo [] || {surfaceIsWater _target}) then {
        _target = +_center;
    };

    _entry set [3,time];
    ITW_CLASH_CommanderParity_AnchorGroups set [_key,_entry];
    _group setVariable ["ITW_CLASH_CommanderParity_AnchorOrderPending",true];

    ["order-requested",[
        _objectiveIndex,_entry#1,
        round (leader _group distance2D _flag),_target
    ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;

    [_group,_objectiveIndex,_target,_hq] spawn {
        params ["_group","_objectiveIndex","_target","_hq"];
        if (isNull _group || {isNull _hq}) exitWith {};

        // HAL may have made this squad its own garrison for the same ground
        // (HQReset.sqf:239-307). That pick's Busy would stop HAL_GoDef on
        // entry and reads as a HAL order below, so the squad is taken back
        // first and the thread waits out the probe. Not during a lift: that
        // squad is deferred below exactly as before.
        if !([_group] call ITW_CLASH_CommanderParity_fnc_IsInLift) then {
            [_group,"anchor-order"] call ITW_CLASH_CommanderParity_fnc_ReleaseGarrison;
            private _settleBy = time + ITW_CLASH_GarrisonBusyProbeWait + 5;
            while {
                !isNull _group
                && {
                    ([_group,"anchor-order"] call
                        ITW_CLASH_CommanderParity_fnc_SettleGarrisonBusy)
                    isEqualTo "probing"
                }
                && {time < _settleBy}
            } do {sleep 1};
        };
        if (isNull _group) exitWith {};

        // Checked here, at the write, because the squad can be tasked between
        // the audit that chose it and this thread getting scheduled.
        if ([_group] call ITW_CLASH_CommanderParity_Anchor_fnc_IsHALCommitted) exitWith {
            _group setVariable [
                "ITW_CLASH_CommanderParity_AnchorOrderPending",nil
            ];
            ["order-deferred",[
                _objectiveIndex,
                [_group] call ITW_CLASH_fnc_GroupId,
                "hal-committed"
            ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
        };

        _group setVariable ["Break",true];
        _group setVariable ["Defending",false];
        {
            _hq setVariable [
                _x,(_hq getVariable [_x,[]]) - [_group]
            ];
        } forEach ["RydHQ_DefSpot","RydHQ_Def"];

        sleep 6;
        if (
            isNull _group || {isNull _hq}
            || {!(_group getVariable ["ITW_CLASH_DualHALManaged",false])}
            || {
                (_group getVariable [
                    "ITW_CLASH_CommanderParity_AnchorObjective",-1
                ]) != _objectiveIndex
            }
            || {[_group] call ITW_CLASH_fnc_IsHALExhausted}
        ) exitWith {
            if (!isNull _group) then {
                _group setVariable [
                    "ITW_CLASH_CommanderParity_AnchorOrderPending",nil
                ];
            };
        };

        _group setVariable ["Break",false];
        _group setVariable ["Defending",false];

        private _defSpot = +(_hq getVariable ["RydHQ_DefSpot",[]]);
        _defSpot pushBackUnique _group;
        _hq setVariable ["RydHQ_DefSpot",_defSpot];

        private _angle = _hq getVariable ["RydHQ_Angle",0];
        [[
            _group,_target,0,0,false,_angle,_hq
        ],HAL_GoDef] call RYD_Spawn;

        _group setVariable ["ITW_CLASH_CommanderParity_AnchorOrderPending",nil];
        ["order-issued",[
            _objectiveIndex,
            [_group] call ITW_CLASH_fnc_GroupId,
            _target
        ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
    };
    true
};

ITW_CLASH_CommanderParity_Anchor_fnc_RequestRefill = {
    params ["_objectiveIndex",["_reason","anchor-deficit"],["_deficit",1]];
    private _key = str _objectiveIndex;
    private _entry = ITW_CLASH_CommanderParity_AnchorRefills getOrDefault [_key,[]];
    private _grace = missionNamespace getVariable [
        "ITW_CLASH_AnchorRefillGrace",120
    ];

    if (_entry isNotEqualTo [] && {(_entry#0) isEqualTo "assigned"}) then {
        private _group = _entry#1;
        if (
            !isNull _group
            && {([units _group] call ITW_CLASH_fnc_CountConscious) > 0}
            && {time - (_entry#2) < _grace}
        ) exitWith {false};

        ["refill-retry",[
            _objectiveIndex,
            if (isNull _group) then {"<null>"} else {
                [_group] call ITW_CLASH_fnc_GroupId
            },
            time - (_entry#2)
        ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
        _entry = [];
    };
    if (_entry isNotEqualTo [] && {(_entry#0) isEqualTo "pending"}) exitWith {
        false
    };

    ITW_CLASH_CommanderParity_AnchorRefills set [
        _key,["pending",grpNull,time,_reason,_deficit]
    ];
    ["deficit",[
        _objectiveIndex,_reason,_deficit,
        missionNamespace getVariable ["ITW_CLASH_MinAnchorSoldiers",6]
    ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
    true
};

ITW_CLASH_CommanderParity_Anchor_fnc_NextRefill = {
    if (!isServer || {isNil "ITW_PlayerSide"}) exitWith {-1};
    private _nextObjective = -1;
    {
        private _objectiveIndex = _x#0;
        private _entry = ITW_CLASH_CommanderParity_AnchorRefills getOrDefault [
            str _objectiveIndex,[]
        ];
        if (_entry isNotEqualTo [] && {(_entry#0) isEqualTo "pending"}) exitWith {
            _nextObjective = _objectiveIndex;
        };
    } forEach (call ITW_CLASH_CommanderParity_Anchor_fnc_HeldObjectives);
    _nextObjective
};

ITW_CLASH_CommanderParity_Anchor_fnc_AcknowledgeRefill = {
    params ["_group","_objectiveIndex"];
    if (isNull _group || {_objectiveIndex < 0}) exitWith {false};
    if (((units _group) findIf {isPlayer _x}) >= 0) exitWith {false};

    private _held = call ITW_CLASH_CommanderParity_Anchor_fnc_HeldObjectives;
    if ((_held findIf {(_x#0) == _objectiveIndex}) < 0) exitWith {false};

    private _key = str _objectiveIndex;
    private _entry = ITW_CLASH_CommanderParity_AnchorRefills getOrDefault [_key,[]];
    if (_entry isEqualTo [] || {!((_entry#0) isEqualTo "pending")}) exitWith {
        false
    };

    _group setVariable [
        "ITW_CLASH_CommanderParity_AnchorRefillObjective",_objectiveIndex
    ];
    _group setVariable [
        "ITW_CLASH_DualHALObjectiveAffinity",_objectiveIndex
    ];
    _group setVariable ["ITW_CLASH_AssignedObjective",_objectiveIndex];
    VAR_SET_OBJ_IDX(_group,_objectiveIndex);
    ITW_CLASH_CommanderParity_AnchorRefills set [
        _key,["assigned",_group,time,_entry#3,_entry#4]
    ];

    ["refill-assigned",[
        _objectiveIndex,
        [_group] call ITW_CLASH_fnc_GroupId,
        count units _group
    ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
    true
};

ITW_CLASH_CommanderParity_Anchor_fnc_ApplyCommanderDoctrine = {
    if (isNil "ITW_PlayerSide") exitWith {false};
    private _hq = [ITW_PlayerSide] call
        ITW_CLASH_CommanderParity_fnc_GetCommanderForSide;
    if (isNull _hq) exitWith {false};

    private _active = call ITW_CLASH_fnc_GetActiveObjectives;
    private _held = call ITW_CLASH_CommanderParity_Anchor_fnc_HeldObjectives;

    /*
        The order is COLOSSUS's when COLOSSUS is live.

        This used to be "attack if we hold fewer objectives than are active,
        otherwise defend", which never looked at the enemy. Holding everything
        active is not a reason to stop fighting: in run4 both objectives read
        held, so this said DEFEND for 88 consecutive assessments while COLOSSUS
        was reporting one of them VULNERABLE with the force to take it.

        This function is also called from the anchor audit, so leaving the
        write here would stamp DEFEND back over COLOSSUS's order on the next
        audit. The rest of the doctrine below still applies either way; only
        the order moves.
    */
    private _colossusOwns = !(missionNamespace getVariable [
        "ITW_CLASH_ColossusAdvisoryOnly",true
    ]) && {missionNamespace getVariable ["ITW_CLASH_ColossusReady",false]};

    if (!_colossusOwns) then {
        private _order = if ((count _held) < (count _active)) then {
            "ATTACK"
        } else {
            "DEFEND"
        };
        RydHQB_Order = _order;
        _hq setVariable ["RydHQ_Order",_order];
    };
    // v5: through the global as well. SitRep put the boot values back each
    // cycle, and the reserve ratio flapped between the boot 0.15 and this.
    {
        [_hq,_x#0,_x#1] call ITW_CLASH_CommanderParity_fnc_SetValue;
    } forEach [
        ["Berserk",false],
        ["AttackAlways",false],
        ["IdleDef",true],
        ["DefendObjectives",1],
        ["CRDefRes",missionNamespace getVariable ["ITW_CLASH_ReserveRatio",0.20]]
    ];
    true
};


/*
    Public parity surface used by shared source.

    ITW_Attack does not know that Commander B currently needs an anchor shim; it
    asks the parity layer whether this side has refill demand. This keeps the
    shared spawner from depending on a behavior-specific BLUFOR implementation.
*/
ITW_CLASH_CommanderParity_fnc_NextAnchorRefill = {
    call ITW_CLASH_CommanderParity_Anchor_fnc_NextRefill
};

ITW_CLASH_CommanderParity_fnc_AcknowledgeAnchorRefill = {
    _this call ITW_CLASH_CommanderParity_Anchor_fnc_AcknowledgeRefill
};

ITW_CLASH_CommanderParity_Anchor_fnc_Audit = {
    if (
        !isServer
        || {isNil "ITW_PlayerSide"}
        || {!(missionNamespace getVariable ["ITW_CLASH_DualHALReady",false])}
    ) exitWith {[]};

    private _held = call ITW_CLASH_CommanderParity_Anchor_fnc_HeldObjectives;
    private _heldKeys = _held apply {str (_x#0)};
    private _minimum = missionNamespace getVariable [
        "ITW_CLASH_MinAnchorSoldiers",6
    ];
    private _auditGrace = missionNamespace getVariable [
        "ITW_CLASH_AnchorAuditGrace",75
    ];
    private _orderCooldown = missionNamespace getVariable [
        "ITW_CLASH_AnchorOrderCooldown",60
    ];

    {
        if !(_x in _heldKeys) then {
            [parseNumber _x,"objective-not-held"] call
                ITW_CLASH_CommanderParity_Anchor_fnc_Clear;
        };
    } forEach +(keys ITW_CLASH_CommanderParity_AnchorGroups);
    {
        if !(_x in _heldKeys) then {
            ITW_CLASH_CommanderParity_AnchorRefills deleteAt _x;
        };
    } forEach +(keys ITW_CLASH_CommanderParity_AnchorRefills);

    private _coverage = [];
    {
        _x params ["_objectiveIndex","_flag"];
        private _key = str _objectiveIndex;
        private _radius = [
            _objectiveIndex
        ] call ITW_CLASH_fnc_GetObjectiveRadius;
        private _center = [
            _objectiveIndex,_flag
        ] call ITW_CLASH_fnc_GetObjectiveCenter;
        private _entry = ITW_CLASH_CommanderParity_AnchorGroups getOrDefault [_key,[]];
        private _anchor = if (_entry isEqualTo []) then {
            grpNull
        } else {
            _entry#0
        };

        private _valid = !isNull _anchor && {
            [_anchor,_objectiveIndex] call
                ITW_CLASH_CommanderParity_Anchor_fnc_IsEligible
        };
        if (!_valid && {_entry isNotEqualTo []}) then {
            [_objectiveIndex,"dead-or-ineligible"] call
                ITW_CLASH_CommanderParity_Anchor_fnc_Clear;
            _entry = [];
            _anchor = grpNull;
        };

        private _alive = if (isNull _anchor) then {0} else {
            [units _anchor] call ITW_CLASH_fnc_CountConscious
        };
        private _inside = if (isNull _anchor) then {0} else {
            [units _anchor,_center,_radius] call
                ITW_CLASH_fnc_CountConscious
        };

        if (
            isNull _anchor || {
                _alive < _minimum || {_inside < _minimum}
            }
        ) then {
            private _candidate = [
                _objectiveIndex,_flag,_radius
            ] call ITW_CLASH_CommanderParity_Anchor_fnc_Select;
            private _candidateAlive = if (isNull _candidate) then {
                0
            } else {
                [units _candidate] call ITW_CLASH_fnc_CountConscious
            };
            private _candidateInside = if (isNull _candidate) then {
                0
            } else {
                [units _candidate,_center,_radius] call
                    ITW_CLASH_fnc_CountConscious
            };

            if (
                !isNull _candidate
                && {!(_candidate isEqualTo _anchor)}
                && {
                    isNull _anchor || {
                        _candidateAlive >= _minimum
                        && {
                            _alive < _minimum || {
                                _candidateInside >= _minimum
                                && {_inside < _minimum}
                            }
                        }
                    }
                }
            ) then {
                if (!isNull _anchor) then {
                    [_objectiveIndex,"promoted-replacement"] call
                        ITW_CLASH_CommanderParity_Anchor_fnc_Clear;
                };

                private _id = [
                    _candidate
                ] call ITW_CLASH_fnc_GroupId;
                _candidate setVariable [
                    "ITW_CLASH_AnchorObjective",_objectiveIndex
                ];
                _candidate setVariable [
                    "ITW_CLASH_CommanderParity_AnchorObjective",_objectiveIndex
                ];
                _candidate setVariable [
                    "ITW_CLASH_CommanderParity_AnchorAssignedAt",time
                ];
                ITW_CLASH_CommanderParity_AnchorGroups set [
                    _key,[_candidate,_id,time,-1000]
                ];
                ["promoted",[
                    _objectiveIndex,_id,_candidateAlive,
                    _candidateInside,
                    round (leader _candidate distance2D _flag)
                ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;

                _entry = ITW_CLASH_CommanderParity_AnchorGroups get _key;
                _anchor = _candidate;
                _alive = _candidateAlive;
                _inside = _candidateInside;
            };
        };

        if (!isNull _anchor && {_inside < _minimum}) then {
            private _lastOrder = _entry#3;
            if (time - _lastOrder >= _orderCooldown) then {
                [
                    _anchor,_objectiveIndex,_flag,_radius
                ] call ITW_CLASH_CommanderParity_Anchor_fnc_Order;
                _entry = ITW_CLASH_CommanderParity_AnchorGroups getOrDefault [
                    _key,_entry
                ];
            };
        };

        private _state = if (_inside >= _minimum) then {
            "COVERED"
        } else {
            if (isNull _anchor) then {
                "VACANT"
            } else {
                if (_alive < _minimum) then {
                    "DEGRADED"
                } else {
                    "MOVING"
                }
            }
        };

        if (_state isEqualTo "COVERED") then {
            if (
                ITW_CLASH_CommanderParity_AnchorRefills getOrDefault [_key,[]]
                isNotEqualTo []
            ) then {
                ITW_CLASH_CommanderParity_AnchorRefills deleteAt _key;
                ["refill-satisfied",[
                    _objectiveIndex,_inside
                ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
            };
        } else {
            private _assignedAt = if (_entry isEqualTo []) then {
                0
            } else {
                _entry#2
            };
            if (
                isNull _anchor
                || {_alive < _minimum}
                || {time - _assignedAt >= _auditGrace}
            ) then {
                [
                    _objectiveIndex,
                    toLowerANSI _state,
                    _minimum - _inside
                ] call ITW_CLASH_CommanderParity_Anchor_fnc_RequestRefill;
            };
        };

        private _refill = ITW_CLASH_CommanderParity_AnchorRefills getOrDefault [
            _key,[]
        ];
        _coverage pushBack [
            _objectiveIndex,
            if (_entry isEqualTo []) then {"<none>"} else {_entry#1},
            _alive,_inside,_state,
            if (_refill isEqualTo []) then {"none"} else {_refill#0}
        ];
    } forEach _held;

    call ITW_CLASH_CommanderParity_Anchor_fnc_ApplyConstraints;
    call ITW_CLASH_CommanderParity_Anchor_fnc_ApplyCommanderDoctrine;

    private _signature = str [
        missionNamespace getVariable ["ITW_ZoneIndex",-1],
        _coverage
    ];
    if (_signature != ITW_CLASH_CommanderParity_AnchorLastSignature) then {
        ITW_CLASH_CommanderParity_AnchorLastSignature = _signature;
        ["coverage",[
            missionNamespace getVariable ["ITW_ZoneIndex",-1],
            _coverage
        ]] call ITW_CLASH_CommanderParity_Anchor_fnc_Log;
    };
    _coverage
};

[] spawn {
    scriptName "ITW_CLASH_CommanderParity";
    private _deadline = diag_tickTime + 600;
    waitUntil {
        sleep 0.25;
        diag_tickTime >= _deadline || {
            missionNamespace getVariable ["ITW_CLASH_DualHALReady",false]
            && {!isNil "ITW_PlayerSide"}
            && {!isNil "HAL_GoDef"}
            && {!isNil "RYD_Spawn"}
        }
    };
    if (diag_tickTime >= _deadline) exitWith {
        diag_log "CLASH BOOT | commander-parity-timeout | native HAL defense retained";
    };

    ITW_CLASH_CommanderParity_AnchorReady = true;
    ITW_CLASH_CommanderParityReady = true;
    diag_log format [
        "CLASH BOOT | commander-parity-ready | version=%1 sections=projection,anchor minimum=%2 playerExcluded=true sofExcluded=true refill=impasse-friendly nativeHALDefense=true anchorSkipsHALCommitted=true garrisonRelease=true garrisonBusyProbe=%3",
        ITW_CLASH_CommanderParityVersion,
        missionNamespace getVariable ["ITW_CLASH_MinAnchorSoldiers",6],
        ITW_CLASH_GarrisonBusyProbeWait
    ];

    while {isNil "ITW_GameOver" || {!ITW_GameOver}} do {
        call ITW_CLASH_CommanderParity_Anchor_fnc_Audit;
        sleep 2;
    };
};

true
