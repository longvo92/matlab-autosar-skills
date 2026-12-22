---
name: autosar-mapping
description: Compare or apply a Classic AUTOSAR mapping specification (JSON or Excel) to a Simulink SWC - sender-receiver ports, runnables, IRVs, calibration parameters, measurement signals and states, data stores (PIM/NVRAM), client/server function calls, SwAddrMethods and code packaging - with preview, naming rules, rollback and validation. Use when the user wants to start or init an AUTOSAR mapping without a specification, map a model to AUTOSAR from a table, check a mapping against a specification, map calibrations (`*_C`) and measurement points (`*_MP`) by naming convention, or rename ports or runnables to the project convention. Not for Adaptive AUTOSAR, mode ports, BSW service callers (Dem, NvM, FiM) or compositions.
---

# Map a Simulink SWC to AUTOSAR

The specification is the source of truth. The script computes the difference and applies it; do not write ad-hoc `mapInport` or `mapParameter` calls for what the script covers.

Needs MATLAB with Simulink and AUTOSAR Blockset (tested on R2024a). `<skill>` is this folder.

## Init: no specification yet

Use this when the user asks to init or start a mapping, or has no table. Look first, then ask; never ask what the model already answers.

1. **Look.** Run a dry init. It writes nothing:
   ```
   matlab -batch "addpath('<skill>/scripts'); initMappingSpec('Model.slx');"
   ```
2. **Ask once**, in one message, in the user's language. Show the current value as the default, so that "ok" is a complete answer. Leave out questions whose section is empty in this model:
   - Package for interfaces? (`draft.interfacePackage`)
   - Names of ports, interfaces and IRVs? Show one real example from this model, e.g. `VehSpd` -> `Rp_VehSpd`, `IfVehSpd`.
   - Names of runnables? e.g. `SpdCtrl_10ms`.
   - Implicit or explicit access by default? Which ports differ?
   - Is the calibration and measurement convention right (`*_C`, `*_MP`)?
   - Mapped model only: keep today's names (`Keep`) or rename to the convention?
   - Every `review` line, e.g. the period of an exported function.
3. **Save the answers** in a copy of `rules/autosar_rules.json` next to the model, not in this skill folder. Change the `draft` templates and the matching patterns (`receiverPortPattern`, ...) together. If that file already exists, use it and ask only about what is new.
4. **Write the specification** as `.xlsx` if the user wants to edit it in Excel, else `.json`:
   ```
   matlab -batch "addpath('<skill>/scripts'); initMappingSpec('Model.slx',struct('OutputFile','Model_mapping.xlsx','RulesFile','autosar_rules.json'));"
   ```
   Then enter the answers that the templates cannot express (single access modes, periods). Existing files are never overwritten.
5. **Let the user review the file.** Report `issues` and every `skipped` line. Then continue with the preview below, with the same `RulesFile`. If `needsDefault` is 1, add `'CreateDefault',true`.

If no one can answer, use the defaults, mark them as assumptions, and stop before apply.

## Workflow

1. **Get the specification.** If there is none, use Init above. Otherwise use the user's `.json` or `.xlsx`. If their table has another layout, convert it to [the specification format](references/mapping-spec.md) and show the result. Never invent a port, interface or element name that the source does not give; ask.
   For calibrations and measurement points, draft the specification from the names in an already mapped model:
   ```
   matlab -batch "addpath('<skill>/scripts'); draftDataSpec('Model.slx',struct('OutputFile','data.json'));"
   ```
   The convention is in `rules/autosar_rules.json`: a parameter `*_C` is a calibration (`ReadWrite`); any other parameter is an ordinary constant or enumeration and is left alone; a signal, state or data store `*_MP` is a measurement point (`ReadOnly`). Report every `skipped` line: those points will **not** be measurable. The draft and the port specification can be applied one after the other.
2. **Preview** (changes nothing):
   ```
   matlab -batch "addpath('<skill>/scripts'); mapAutosarSwc('Model.slx','spec.json',struct('OutputFile','preview.json'));"
   ```
3. **Report the preview**: errors first, then the actions as a short table (what, from, to), then warnings. `unused` lists ports and interfaces that nothing would reference.
4. **Apply only after the user agrees** to that preview, unless they already asked to apply:
   ```
   matlab -batch "addpath('<skill>/scripts'); mapAutosarSwc('Model.slx','spec.json',struct('Mode','apply','Save',true,'OutputFile','apply.json'));"
   ```
   With `-batch`, `Save` must be true or the changes are lost when MATLAB exits.
5. **Report** `status`, `validation.state`, the backup path and remaining warnings.

## Options that need the user's decision

| Option | Effect |
|---|---|
| `CreateDefault` | Creates a default mapping on a model that has none. The preview then cannot list the later changes. |
| `RemoveUnused` | Deletes everything in `unused`. A port may be unused because the model is unfinished. |
| `RequireValid = false` | Keeps the changes although validation failed. Use only to repair a model that was already invalid. |

## Status

| Status | Meaning |
|---|---|
| `IN_SYNC` | Model matches the specification. |
| `CHANGES_PENDING` | Preview found changes. |
| `BLOCKED` | Nothing was changed; fix the issues with severity `error`. |
| `APPLIED` | Applied, read back and saved if `saved` is true. |
| `FAILED_ROLLED_BACK` | Apply failed; the model was reloaded from disk. |

`validation.state: NOT_RUN` is not a pass. Validation covers the AUTOSAR configuration only, not simulation, generated code or integration.

See [troubleshooting](references/troubleshooting.md) for issue codes.

## Limits

- Never call `autosar.api.create(model, 'init')` or `autosar.api.delete`: they discard the existing mapping.
- Never edit the `.slx` archive, generated C or exported ARXML by hand.
- Component name, package paths of generated types and data types are not covered.
- Only **model workspace** parameters can be mapped. Calibrations in the base workspace or a data dictionary give `PARAMETER_NOT_FOUND`; do not move them without asking.
- A new client-server operation copies its arguments from the operation mapped today. Existing operations are not changed.
- Clearing a property (for example an old `longName`) is not possible: empty fields mean "leave as is".
- Models linked to a shared AUTOSAR interface dictionary (`.sldd`) are untested: rollback reloads only the model file.
- Naming patterns in `rules/autosar_rules.json` are examples. Replace them with the project's rules, or pass `RulesFile`.
