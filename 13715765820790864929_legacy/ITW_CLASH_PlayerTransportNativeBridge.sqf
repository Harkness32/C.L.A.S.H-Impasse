#include "defines.hpp"

if (!isServer) exitWith {false};
if (isNil "ITW_AllyLoadIntoVehManager" || {isNil "ITW_AllyLoadGrpIntoVeh"}) exitWith {false};

ITW_CLASH_PlayerTransportNativeBridgeVersion = 9;
ITW_CLASH_PlayerTransport_fnc_NativeLoadIntoVehManager = ITW_AllyLoadIntoVehManager;
ITW_CLASH_PlayerTransport_fnc_NativeLoadGrpIntoVeh = ITW_AllyLoadGrpIntoVeh;

/*
    HAL_SCargo is a complete transport executor, not merely a carrier selector:
    it reserves the carrier, moves it to pickup, assigns cargo seats, waits for
    embarkation, owns the transport leg and owns terminal cleanup/RTB. Therefore
    C.L.A.S.H. observes and protects that lifecycle but never starts a second
    physical GET IN / GET OUT executor for the same HAL request.
*/

// Active HAL requests are retired by the passive SCargo-state monitor below.
// Do not make a live pickup disappear merely because a wall-clock lease elapsed.
ITW_CLASH_PlayerTransport_fnc_GetContract = {
    params ["_group"];
    if (isNull _group) exitWith {createHashMap};
    private _contract = _group getVariable [
        "ITW_CLASH_PlayerTransportContract",createHashMap
    ];
    if !(_contract isEqualType createHashMap) exitWith {createHashMap};
    private _state = _contract getOrDefault ["state",""];
    private _active = _state in ["HAL_DEMAND","HAL_ASSIGNED","EMBARKED"];
    if (!_active && {(_contract getOrDefault ["expiresAt",0]) < time}) exitWith {
        _group setVariable ["ITW_CLASH_PlayerTransportContract",nil];
        createHashMap
    };
    _contract
};

ITW_CLASH_PlayerTransport_fnc_CargoAboardCarrier = {
    params ["_group","_carrier"];
    if (isNull _group || {isNull _carrier}) exitWith {false};
    (units _group findIf {
        alive _x && {vehicle _x == _carrier}
    }) >= 0
};

ITW_CLASH_PlayerTransport_fnc_IsPlayerCarrier = {
    params ["_carrier"];
    if (isNull _carrier) exitWith {false};
    private _pilot = currentPilot _carrier;
    !isNull _pilot && {isPlayer _pilot}
};

/*
    ITW's player vehicle actions are already the canonical UI for ejecting or
    parachuting allied cargo. Native ITW boarding normally owns the
    ITW_transportGroups membership and the per-group unload thread. HAL_SCargo
    bypasses that loader, so C.L.A.S.H. mirrors only this player-facing state and
    invokes ITW's native paradrop routine when the player presses the existing
    action. HAL retains all waypoint and transport-order authority.
*/
ITW_CLASH_PlayerTransport_fnc_UnregisterITWPassengerState = {
    params ["_group","_carrier",["_reason","physical-unlink"]];
    if (isNull _carrier) exitWith {false};

    private _groups = +(_carrier getVariable ["ITW_transportGroups",[]]);
    private _hadGroup = _group in _groups;
    if (_hadGroup) then {
        _groups = _groups - [_group];
        _carrier setVariable ["ITW_transportGroups",_groups,true];
    };
    _group setVariable ["ITW_CLASH_PlayerTransportNativeCarrier",nil];

    if (_groups isEqualTo []) then {
        _carrier setVariable ["ITW_AllyCrewEject",false,true];
    };

    if (_hadGroup) then {
        ["itw-player-transport-state-cleared",[
            [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
            typeOf _carrier,_reason,count _groups
        ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    };
    _hadGroup
};

ITW_CLASH_PlayerTransport_fnc_MonitorITWPassengerControl = {
    params ["_group","_carrier","_contractId"];
    scriptName "ITW_CLASH_PlayerTransportITWPassengerControl";
    if (isNull _group || {isNull _carrier}) exitWith {};

    private _triggered = false;
    waitUntil {
        sleep 0.2;
        if (isNull _group || {isNull _carrier}) exitWith {true};

        private _contract = _group getVariable [
            "ITW_CLASH_PlayerTransportContract",createHashMap
        ];
        if !(_contract isEqualType createHashMap && {count _contract > 0}) exitWith {true};
        if ((_contract getOrDefault ["id",""]) isNotEqualTo _contractId) exitWith {true};
        if !([_group,_carrier] call ITW_CLASH_PlayerTransport_fnc_CargoAboardCarrier) exitWith {true};

        if (_carrier getVariable ["ITW_AllyCrewEject",false]) exitWith {
            _triggered = true;
            true
        };
        false
    };

    if (!_triggered || {isNull _group} || {isNull _carrier}) exitWith {};

    private _paradrop = ITW_ELEVATION_GT(_carrier,15);
    if (_paradrop) then {
        [_carrier,_group] call ITW_AllyParadropCargo;
        [units _group,leader _group] remoteExec ["doFollow",leader _group];
    } else {
        {
            if (alive _x && {vehicle _x == _carrier}) then {
                moveOut _x;
                sleep 2;
            };
        } forEach units _group;
    };

    _carrier setVariable ["ITW_AllyEntryTimeout",time + 30];
    [_group,_carrier,if (_paradrop) then {"player-parachute"} else {"player-eject"}] call
        ITW_CLASH_PlayerTransport_fnc_UnregisterITWPassengerState;

    ["itw-player-transport-command-executed",[
        _contractId,
        [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
        typeOf _carrier,
        if (_paradrop) then {"PARADROP"} else {"EJECT"}
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;
};

ITW_CLASH_PlayerTransport_fnc_RegisterITWPassengerState = {
    params ["_group","_carrier","_contractId"];
    if (isNull _group || {isNull _carrier}) exitWith {false};
    if !([_carrier] call ITW_CLASH_PlayerTransport_fnc_IsPlayerCarrier) exitWith {false};

    private _groups = +(_carrier getVariable ["ITW_transportGroups",[]]);
    private _already = _group in _groups;
    _groups pushBackUnique _group;
    _carrier setVariable ["ITW_transportGroups",_groups,true];
    _group setVariable ["ITW_CLASH_PlayerTransportNativeCarrier",_carrier];

    if (!_already) then {
        ["itw-player-transport-state-registered",[
            _contractId,
            [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
            typeOf _carrier,count _groups
        ]] call ITW_CLASH_PlayerTransport_fnc_Log;
        [_group,_carrier,_contractId] spawn
            ITW_CLASH_PlayerTransport_fnc_MonitorITWPassengerControl;
    };
    true
};

/*
    HAL planning arrays are lossy metadata. A live ferry retask lock is an
    authority invariant, so it must be continuously asserted just like service
    quarantine. Preserve ApplyRetaskLock's original ownership ledger: this
    reconciler only restores missing memberships and never rewrites
    ITW_CLASH_TransportRetaskOwned.
*/
/*
    How long a carrier may sit still with a squad aboard before the contract
    is written off.

    Hark: "the squad inside of it never had a move mark, why is that?"

    Because EnsureRetaskLock puts the CARGO group into RydHQ_NoAttack,
    RydHQ_NoRecon and RydHQ_NoDef for the life of the contract. That is right
    in itself - a squad riding to a destination must not be re-tasked halfway -
    and it means the squad has no orders of its own by design. Its movement is
    supposed to come from the carrier.

    When the carrier does not move, nothing does. The watch had no opinion
    about that: expiresAt is only consulted for an INACTIVE contract, so a
    stalled-but-assigned one ran to the 1800s hard deadline. Thirty minutes of
    a squad with no move marker, inside an aircraft with no orders.

    A carrier that has not moved 50m in this long, with passengers aboard, is
    not flying them anywhere. Ending the contract releases the lock and gives
    the squad back to HAL, which is a far better answer than both of them
    waiting out the half hour.
*/
ITW_CLASH_PlayerTransportStallTimeout = missionNamespace getVariable [
    "ITW_CLASH_PlayerTransportStallTimeout",180
];
ITW_CLASH_PlayerTransportStallDistance = missionNamespace getVariable [
    "ITW_CLASH_PlayerTransportStallDistance",50
];

ITW_CLASH_PlayerTransport_fnc_EnsureRetaskLock = {
    params ["_group",["_source","reconcile"]];
    if (isNull _group) exitWith {false};

    if !(_group getVariable ["ITW_CLASH_TransportRetaskLock",false]) then {
        if (!isNil "ITW_CLASH_PlayerTransport_fnc_ApplyRetaskLock") then {
            [_group] call ITW_CLASH_PlayerTransport_fnc_ApplyRetaskLock;
        };
    };
    if !(_group getVariable ["ITW_CLASH_TransportRetaskLock",false]) exitWith {false};

    private _hq = if (!isNil "ITW_CLASH_fnc_GetCommanderForGroup") then {
        [_group] call ITW_CLASH_fnc_GetCommanderForGroup
    } else {grpNull};
    if (isNull _hq) exitWith {false};

    private _changed = [];
    {
        private _name = _x;
        private _members = +(_hq getVariable [_name,[]]);
        if !(_group in _members) then {
            _members pushBackUnique _group;
            _hq setVariable [_name,_members];
            _changed pushBack _name;
        };
    } forEach ["RydHQ_NoAttack","RydHQ_NoRecon","RydHQ_NoDef"];

    if (_changed isNotEqualTo []) then {
        private _contract = _group getVariable [
            "ITW_CLASH_PlayerTransportContract",createHashMap
        ];
        ["hal-retask-lock-reconciled",[
            [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
            if (_contract isEqualType createHashMap) then {
                _contract getOrDefault ["id",""]
            } else {""},
            if (_contract isEqualType createHashMap) then {
                _contract getOrDefault ["state",""]
            } else {""},
            _source,+_changed
        ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    };
    true
};

// Contract retirement and retask-lock retirement are separate events. HAL can
// clear CargoCheckPending immediately after embarkation; that is not permission
// to expose embarked infantry to attack/recon/defense planning. If a contract
// end is observed while any living cargo remains linked to the carrier, retain
// both the contract and lock and complete retirement only after physical unlink.
/*
    A lift HAL queued pays its pilot the same as one the pilot asked for.

    Austerity paid TRANSPORT_LIFT only for the task-menu request, which takes
    its squad off HAL. A lift HAL itself queued for a player carrier finished
    here and told no one, so the pilot earned nothing (2026-11-07 20:44, Alpha
    1-6 landed by a player UH-1Y). The delivery is HAL's own: SCargo cleared
    its pending flag with the squad seated. The squad has to be alive and either
    near its destination or well on the way to it, so a lift that turned back
    home does not pay. The players crewing the carrier are the roster.
*/
ITW_CLASH_PlayerTransportDeliveries = createHashMap;
ITW_CLASH_PlayerTransportDeliveryRadius = missionNamespace getVariable [
    "ITW_CLASH_PlayerTransportDeliveryRadius",1500
];
ITW_CLASH_PlayerTransportDeliveryGain = missionNamespace getVariable [
    "ITW_CLASH_PlayerTransportDeliveryGain",1000
];

ITW_CLASH_PlayerTransport_fnc_RecordDelivery = {
    params ["_group","_contract","_carrier","_contractId"];
    private _living = (units _group) select {alive _x};
    if (_living isEqualTo []) exitWith {false};
    private _destination = _contract getOrDefault ["destination",[]];
    private _from = _contract getOrDefault ["embarkedFrom",[]];
    if (_destination isEqualTo [] || {_from isEqualTo []}) exitWith {false};
    private _here = getPosATL (_living#0);
    private _left = _here distance2D _destination;
    private _gained = (_from distance2D _destination) - _left;

    private _crew = [];
    {
        if (isPlayer _x && {!(_x in units _group)}) then {
            _crew pushBackUnique [getPlayerUID _x,name _x];
        };
    } forEach (
        (units (_contract getOrDefault ["carrierGroup",grpNull]))
        + (if (isNull _carrier) then {[]} else {crew _carrier})
    );
    if (_crew isEqualTo []) exitWith {false};

    private _delivered = _left <= ITW_CLASH_PlayerTransportDeliveryRadius
        || {_gained >= ITW_CLASH_PlayerTransportDeliveryGain};
    ["hal-lift-delivery",[
        _contractId,
        [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
        _delivered,round _left,round _gained,_crew apply {_x#1}
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    if (!_delivered) exitWith {false};
    ITW_CLASH_PlayerTransportDeliveries set [_contractId,_crew];
    true
};

ITW_CLASH_PlayerTransport_fnc_EndObservedHALContract = {
    params ["_group","_contractId",["_reason","hal-scargo-ended"]];
    if (isNull _group) exitWith {false};
    private _contract = _group getVariable [
        "ITW_CLASH_PlayerTransportContract",createHashMap
    ];
    if !(_contract isEqualType createHashMap && {count _contract > 0}) exitWith {false};
    if ((_contract getOrDefault ["id",""]) isNotEqualTo _contractId) exitWith {false};

    private _state = _contract getOrDefault ["state",""];
    private _carrier = _contract getOrDefault ["carrier",objNull];
    private _destination = +(_contract getOrDefault ["destination",[]]);
    private _aboard = [_group,_carrier] call
        ITW_CLASH_PlayerTransport_fnc_CargoAboardCarrier;

    if (_aboard) exitWith {
        _contract set ["endDeferredAt",time];
        _contract set ["endDeferredReason",_reason];
        _contract set ["expiresAt",time + ITW_CLASH_PlayerTransportContractLifetime];
        _group setVariable ["ITW_CLASH_PlayerTransportContract",_contract];

        private _deferredId = _group getVariable [
            "ITW_CLASH_PlayerTransportEndDeferredContractId",""
        ];
        if (_deferredId isNotEqualTo _contractId) then {
            _group setVariable [
                "ITW_CLASH_PlayerTransportEndDeferredContractId",_contractId
            ];
            [_group,_carrier,_contractId,_reason] spawn {
                params ["_group","_carrier","_contractId","_reason"];
                scriptName "ITW_CLASH_PlayerTransportDeferredEnd";
                waitUntil {
                    sleep 0.5;
                    if (isNull _group) exitWith {true};
                    private _current = _group getVariable [
                        "ITW_CLASH_PlayerTransportContract",createHashMap
                    ];
                    if !(_current isEqualType createHashMap && {count _current > 0}) exitWith {true};
                    if ((_current getOrDefault ["id",""]) isNotEqualTo _contractId) exitWith {true};
                    [_group,"deferred-unlink-watch"] call
                        ITW_CLASH_PlayerTransport_fnc_EnsureRetaskLock;
                    !([_group,_carrier] call
                        ITW_CLASH_PlayerTransport_fnc_CargoAboardCarrier)
                };
                if (isNull _group) exitWith {};

                private _current = _group getVariable [
                    "ITW_CLASH_PlayerTransportContract",createHashMap
                ];
                if !(_current isEqualType createHashMap && {count _current > 0}) exitWith {
                    _group setVariable ["ITW_CLASH_PlayerTransportEndDeferredContractId",nil];
                };
                if ((_current getOrDefault ["id",""]) isNotEqualTo _contractId) exitWith {
                    _group setVariable ["ITW_CLASH_PlayerTransportEndDeferredContractId",nil];
                };

                _group setVariable ["ITW_CLASH_PlayerTransportEndDeferredContractId",nil];
                [_group,_contractId,_reason + ":physical-unlink"] call
                    ITW_CLASH_PlayerTransport_fnc_EndObservedHALContract;
            };
        };

        ["hal-contract-end-deferred-embarked",[
            _contractId,
            [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
            _state,_reason,
            if (isNull _carrier) then {"<none>"} else {typeOf _carrier},
            +_destination
        ]] call ITW_CLASH_PlayerTransport_fnc_Log;
        true
    };

    if (!isNull _carrier) then {
        [_group,_carrier,"contract-end"] call
            ITW_CLASH_PlayerTransport_fnc_UnregisterITWPassengerState;
    };
    _group setVariable ["ITW_CLASH_PlayerTransportEndDeferredContractId",nil];
    if (!isNil "ITW_CLASH_PlayerTransport_fnc_ClearRetaskLock") then {
        [_group] call ITW_CLASH_PlayerTransport_fnc_ClearRetaskLock;
    };
    _group setVariable ["ITW_CLASH_PlayerTransportContract",nil];
    if (
        _state isEqualTo "EMBARKED"
        && {(_reason find "hal-scargo-pending-cleared") == 0}
    ) then {
        [_group,_contract,_carrier,_contractId] call
            ITW_CLASH_PlayerTransport_fnc_RecordDelivery;
    };

    ["hal-contract-ended",[
        _contractId,
        [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
        _state,_reason,
        if (isNull _carrier) then {"<none>"} else {typeOf _carrier},
        +_destination
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    true
};

/*
    The squad a carrier came for is gone.

    Once the squad is seated on paper, SCargo's wait checks the carrier and
    CargoM and never the squad again (SCargo.sqf:520), and the order file that
    clears CargoM can no longer find the carrier through a dead squad. So the
    carrier waited on its 600 s standstill timer with the Pick Up task open
    (2026-10-31 16:29, Alpha 2-6 wiped out as the pilot arrived). CargoM false
    is SCargo's own exit: it sends the carrier home and replaces the task.
*/
ITW_CLASH_PlayerTransport_fnc_ReleaseCarrier = {
    params ["_carrier","_name"];
    private _carrierGroup = group assignedDriver _carrier;
    if (isNull _carrierGroup) then {_carrierGroup = group driver _carrier};
    if (isNull _carrierGroup) exitWith {false};
    _carrierGroup setVariable ["CargoM" + str _carrierGroup,false];
    private _pilot = currentPilot _carrier;
    if (!isNull _pilot && {isPlayer _pilot}) then {
        (format ["C.L.A.S.H.: Pickup cancelled. %1 is gone.",_name]) remoteExecCall ["systemChat",_pilot];
    };
    ["hal-carrier-released",[_name,typeOf _carrier]] call ITW_CLASH_PlayerTransport_fnc_Log;
    true
};

ITW_CLASH_PlayerTransport_fnc_MonitorObservedHALContract = {
    params ["_group","_contractId"];
    if (isNull _group || {_contractId isEqualTo ""}) exitWith {};
    private _name = groupId _group;

    private _pendingKey = "CargoCheckPending" + str _group;
    private _assignedKey = "AssignedCargo" + str _group;
    private _sawPending = false;
    private _lastCarrier = objNull;
    private _carrierStallFrom = [];
    private _carrierStallSince = 0;
    private _startedAt = time;
    private _hardDeadline = time + 1800;
    private _reason = "hal-scargo-ended";

    while {true} do {
        sleep 0.5;
        if (isNull _group || {{alive _x} count units _group == 0}) exitWith {
            _reason = "cargo-group-lost";
        };

        private _contract = _group getVariable [
            "ITW_CLASH_PlayerTransportContract",createHashMap
        ];
        if !(_contract isEqualType createHashMap && {count _contract > 0}) exitWith {
            _reason = "contract-cleared-externally";
        };
        if ((_contract getOrDefault ["id",""]) isNotEqualTo _contractId) exitWith {
            _reason = "contract-replaced";
        };

        [_group,"active-contract-watch"] call
            ITW_CLASH_PlayerTransport_fnc_EnsureRetaskLock;

        private _pending = _group getVariable [_pendingKey,false];
        if (_pending) then {_sawPending = true};
        private _carrier = _group getVariable [_assignedKey,objNull];

        if (!isNull _carrier && {_carrier != _lastCarrier}) then {
            _lastCarrier = _carrier;
            _carrierStallFrom = getPosATL _carrier;
            _carrierStallSince = time;
            private _carrierGroup = group assignedDriver _carrier;
            if (isNull _carrierGroup) then {_carrierGroup = group driver _carrier};
            _contract set ["carrier",_carrier];
            _contract set ["carrierGroup",_carrierGroup];
            _contract set ["state","HAL_ASSIGNED"];
            _contract set ["assignedAt",time];
            _contract set ["expiresAt",time + ITW_CLASH_PlayerTransportContractLifetime];
            _group setVariable ["ITW_CLASH_PlayerTransportContract",_contract];
            ["hal-carrier-selected",[
                _contractId,
                [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
                typeOf _carrier,
                !isNull currentPilot _carrier && {isPlayer currentPilot _carrier},
                if (isNull _carrierGroup) then {"<null>"} else {
                    [_carrierGroup] call ITW_CLASH_PlayerTransport_fnc_GroupId
                },
                +(_contract getOrDefault ["destination",[]])
            ]] call ITW_CLASH_PlayerTransport_fnc_Log;
        };

        if (!isNull _carrier && {vehicle leader _group == _carrier} && {
            (_contract getOrDefault ["state",""]) != "EMBARKED"
        }) then {
            _contract set ["state","EMBARKED"];
            _contract set ["embarkedAt",time];
            _contract set ["embarkedFrom",getPosATL _carrier];
            _contract set ["expiresAt",time + ITW_CLASH_PlayerTransportContractLifetime];
            _group setVariable ["ITW_CLASH_PlayerTransportContract",_contract];
            [_group,_carrier,_contractId] call
                ITW_CLASH_PlayerTransport_fnc_RegisterITWPassengerState;
            ["hal-contract-embarked",[
                _contractId,
                [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
                typeOf _carrier,
                +(_contract getOrDefault ["destination",[]])
            ]] call ITW_CLASH_PlayerTransport_fnc_Log;
        };

        if (_sawPending && {!_pending}) exitWith {
            _reason = "hal-scargo-pending-cleared";
        };
        if (!_sawPending && {time - _startedAt > 15} && {
            isNull _carrier && {!(_group getVariable ["CargoChosen",false])}
        }) exitWith {
            _reason = "hal-scargo-no-assignment";
        };
        if (time >= _hardDeadline) exitWith {
            _reason = "hal-scargo-monitor-timeout";
        };

        /*
            The carrier is gone, or it is going nowhere.

            Neither was checked. A carrier that gets virtualized by the service
            pool, destroyed, or simply never tasked leaves this contract running
            and the cargo group locked out of every HAL order until the hard
            deadline. Both cases end the contract instead, which releases the
            lock and hands the squad back.
        */
        if (!isNull _lastCarrier && {
            !alive _lastCarrier || {isNull (driver _lastCarrier)}
        }) exitWith {
            _reason = "carrier-lost";
        };
        if (!isNull _lastCarrier) then {
            private _here = getPosATL _lastCarrier;
            private _mark = _carrierStallFrom;
            if (_mark isEqualTo [] || {
                (_here distance2D _mark) > ITW_CLASH_PlayerTransportStallDistance
            }) then {
                _carrierStallFrom = _here;
                _carrierStallSince = time;
            };
        };
        if (
            !isNull _lastCarrier
            && {_carrierStallSince > 0}
            && {(time - _carrierStallSince) >= ITW_CLASH_PlayerTransportStallTimeout}
            && {((crew _lastCarrier) findIf {
                alive _x && {group _x isEqualTo _group}
            }) >= 0}
        ) exitWith {
            _reason = "carrier-stalled";
        };
    };

    if (_reason isEqualTo "cargo-group-lost" && {alive _lastCarrier}) then {
        [_lastCarrier,_name] call ITW_CLASH_PlayerTransport_fnc_ReleaseCarrier;
    };
    if (_reason isNotEqualTo "contract-replaced") then {
        [_group,_contractId,_reason] call
            ITW_CLASH_PlayerTransport_fnc_EndObservedHALContract;
    };
};

ITW_CLASH_PlayerTransport_fnc_ObserveHALDemand = {
    params ["_group","_hq","_destination",["_mode","AUTO"]];
    if (isNull _group || {isNull _hq} || {_destination isEqualTo []}) exitWith {false};
    if (!isNil "ITW_CLASH_DualHAL_fnc_IsPlayerGroup" && {
        [_group] call ITW_CLASH_DualHAL_fnc_IsPlayerGroup
    }) exitWith {false};
    if (_group getVariable ["itwDelivery",false]) exitWith {false};

    private _existing = [_group] call ITW_CLASH_PlayerTransport_fnc_GetContract;
    if (count _existing > 0) exitWith {true};

    ITW_CLASH_PlayerTransportContractSerial = ITW_CLASH_PlayerTransportContractSerial + 1;
    private _id = format [
        "HAL-TRANSPORT-%1-%2",
        round (diag_tickTime * 1000),ITW_CLASH_PlayerTransportContractSerial
    ];
    private _contract = createHashMapFromArray [
        ["id",_id],
        ["cargo",_group],
        ["hq",_hq],
        ["destination",+_destination],
        ["mode",toUpperANSI _mode],
        ["state","HAL_DEMAND"],
        ["createdAt",time],
        ["expiresAt",time + ITW_CLASH_PlayerTransportContractLifetime],
        ["carrier",objNull],
        ["carrierGroup",grpNull],
        ["source","HAL_SCargo"]
    ];
    _group setVariable ["ITW_CLASH_PlayerTransportContract",_contract];
    if (!isNil "ITW_CLASH_PlayerTransport_fnc_ApplyRetaskLock") then {
        [_group] call ITW_CLASH_PlayerTransport_fnc_ApplyRetaskLock;
    };

    ["hal-demand-observed",[
        _id,
        [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
        _hq getVariable ["RydHQ_CodeSign","?"],
        toUpperANSI _mode,+_destination,
        round (leader _group distance2D _destination),
        "hal-owns-physical-execution"
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    [_group,_id] spawn ITW_CLASH_PlayerTransport_fnc_MonitorObservedHALContract;
    true
};

ITW_CLASH_PlayerTransport_fnc_AcquireDeliveryBase = ITW_CLASH_PlayerTransport_fnc_Acquire;
ITW_CLASH_PlayerTransport_fnc_Acquire = {
    params ["_group",["_vehicle",objNull],["_reason","player-ferry-boarding"]];
    if (isNull _group) exitWith {false};
    if (_group getVariable ["itwDelivery",false]) exitWith {
        _this call ITW_CLASH_PlayerTransport_fnc_AcquireDeliveryBase
    };

    private _contract = [_group] call ITW_CLASH_PlayerTransport_fnc_GetContract;
    ["native-proximity-rejected",[
        [_group] call ITW_CLASH_PlayerTransport_fnc_GroupId,
        if (isNull _vehicle) then {"<none>"} else {typeOf _vehicle},
        if (count _contract > 0) then {
            "hal-scargo-owns-physical-execution"
        } else {
            "no-hal-transport-contract"
        },
        if (count _contract > 0) then {_contract getOrDefault ["id",""]} else {""}
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;
    false
};

ITW_CLASH_PlayerTransport_fnc_ThrottleLog = {
    params ["_veh","_key","_event","_payload",["_seconds",15]];
    if (isNull _veh) exitWith {false};
    private _next = _veh getVariable [_key,0];
    if (time < _next) exitWith {false};
    _veh setVariable [_key,time + _seconds];
    [_event,_payload] call ITW_CLASH_PlayerTransport_fnc_Log;
    true
};

ITW_AllyLoadIntoVehManager = {
    scriptName "ITW_AllyLoadIntoVehManager_CLASH_DISABLED";

    /*
        Native Impasse proximity ferry is intentionally disabled under C.L.A.S.H.

        Baseline Impasse scans player-crewed transports parked near a FOB,
        automatically selects nearby infantry, orders them aboard, and then asks
        the player to carry them within TRANSPORT_DROP_MAX_DIST of an objective.
        That creates unsolicited transport jobs outside HAL's employment
        authority and conflicts directly with the explicit HAL transport menu.

        HAL_SCargo remains the sole commander transport executor. Existing
        native loading code is preserved below for compatibility with any
        already-established/explicit lifecycle, but this ambient scanner never
        manufactures a pickup from player proximity.
    */
    ["native-proximity-ferry-disabled",[
        "hal-scargo-sole-dispatch",
        "no-unsolicited-player-pickup",
        TRANSPORT_DROP_MAX_DIST
    ]] call ITW_CLASH_PlayerTransport_fnc_Log;

    waitUntil {
        sleep 30;
        missionNamespace getVariable ["ITW_GameOver",false]
    };
};
ITW_AllyLoadGrpIntoVeh = ITW_CLASH_PlayerTransport_fnc_NativeLoadGrpIntoVeh;

ITW_CLASH_AllyTransportFinalizationWindow = false;
private _managerFinal = ["ITW_AllyLoadIntoVehManager"] call SKL_fnc_CompileFinal;
private _loadFinal = ["ITW_AllyLoadGrpIntoVeh"] call SKL_fnc_CompileFinal;

diag_log format [
    "CLASH BOOT | player-transport-native-bridge-ready | version=%1 manager=%2 loader=%3 halPhysicalExecutor=true nativeITWFerryPreserved=false ambientProximityFerry=false unsolicitedPlayerPickup=false collisionSuppression=true proximityCreatesHALJob=false contractEndUnlockSeparated=true retaskLockReconciled=true itwPassengerStateBridge=true nativePlayerParadrop=true halLiftsPay=true",
    ITW_CLASH_PlayerTransportNativeBridgeVersion,_managerFinal,_loadFinal
];
_managerFinal && _loadFinal