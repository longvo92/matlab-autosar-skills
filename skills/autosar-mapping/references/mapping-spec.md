# Mapping specification

One JSON object, or an `.xlsx` with one sheet per section, named like the section. The first row of each sheet holds the field names below. Leave out sections that are not needed. Unknown fields are errors. Start from a template: [ports, runnables, IRVs](../templates/mapping_template.json), [calibration, measurement, data store, calls, code](../templates/data_mapping_template.json), or [Excel with every sheet](../templates/data_mapping_template.xlsx).

Block paths are relative to the model (`Ctrl/Gain`, not `Model/Ctrl/Gain`). An empty optional field leaves the current value unchanged.

## ports

| Field | Value |
|---|---|
| `block` | Name of the root Inport/Outport or bus element block |
| `direction` | `in` or `out` |
| `port` | AUTOSAR port short name |
| `interface` | Full path of the sender-receiver interface, e.g. `/Company/Interfaces/IfVehSpd` |
| `element` | Data element short name |
| `accessMode` | e.g. `ImplicitReceive`, `ExplicitReceive`, `ImplicitSend`, `ExplicitSend`; the allowed values are in the rules file |

Several blocks may use one port when they agree on interface and direction. Missing interfaces and elements are created.

## runnables

| Field | Value |
|---|---|
| `functionName` | Simulink function: `Initialize`, `Periodic`, or `Periodic:D1`, `Periodic:D2`, ... for multitasking models, `ExportedFunction:<trigger>`, `SimulinkFunction:<name>` (`model-inspect` lists them) |
| `name` | Runnable short name |
| `symbol` | C function name; optional, default `name` |
| `periodMs` | Expected period; optional. Set for `ExportedFunction:`. Otherwise only checked, because the period follows the model's sample time |
| `swAddrMethod` | SwAddrMethod of the runnable code; optional |
| `internalDataSwAddrMethod` | SwAddrMethod of the runnable's internal data; optional |

## dataTransfers

| Field | Value |
|---|---|
| `source` | Path of the Rate Transition block below the model (`RT_Spd`, `Sub/RT_Spd`), or the signal line name in an export-function model |
| `irv` | Inter-runnable variable short name |
| `accessMode` | `Implicit` or `Explicit` |

## parameters (calibration)

| Field | Value |
|---|---|
| `parameter` | Name in the model workspace; the model must use it |
| `role` | `SharedParameter`, `ConstantMemory`, `Auto`; for a parameter with **Argument** set: `PerInstanceParameter`, `PortParameter`, `Auto` |
| `port`, `interface`, `element` | Required for `PortParameter` only (calibration from another component) |
| `isConst` | `true` or `false`; optional |
| common properties | see below |

## measurements

| Field | Value |
|---|---|
| `kind` | `signal` or `state` |
| `source` | Signal: `<block path>:<output port number>`. State: block path |
| `state` | State name, only for blocks with several states |
| `role` | `StaticMemory`, `ArTypedPerInstanceMemory` or `Auto` |
| `shortName` | Variable name in ARXML and code; optional |
| common properties | see below |

Mapping a signal gives it its own memory, so the code generator can no longer optimize it away. This costs RAM.

## dataStores

| Field | Value |
|---|---|
| `block` | Path of the Data Store Memory block |
| `role`, `shortName`, common properties | as for measurements |
| `needsNVRAMAccess`, `restoreAtStart`, `storeAtShutdown` | `true` or `false`; need role `ArTypedPerInstanceMemory` |

## Common properties (all optional)

| Field | Value |
|---|---|
| `swCalibrationAccess` | `ReadOnly` (measure), `ReadWrite` (calibrate) or `NotAccessible` |
| `displayFormat` | e.g. `%5.2f` |
| `swAddrMethod` | Short name of a SwAddrMethod in the model or in `swAddrMethods` |
| `longName` | Free text |
| `isVolatile` | `true` or `false` |

## functionCalls

| Field | Value |
|---|---|
| `functionName` | Client: function name of the Function Caller. Server: name of the Simulink Function |
| `role` | `client` or `server` |
| `port` | Client or server port short name |
| `interface` | Full path of the client-server interface |
| `operation` | Operation short name |

## swAddrMethods

| Field | Value |
|---|---|
| `path` | Full path, e.g. `/Company/SwAddrMethods/CODE_FAST`; created if missing |
| `sectionType` | e.g. `Code`, `Var`, `Const`, `Calprm`, `CalibrationVariables` |

## code

| Field | Value |
|---|---|
| `setting` | `internalDataPackaging` |
| `value` | `Default`, `PrivateGlobal`, `PrivateStructure`, `PublicGlobal`, `PublicStructure` |
