# Issue codes

| Code | What to do |
|---|---|
| `NOT_MAPPED` | Ask whether to create a default mapping, then set `CreateDefault`. |
| `NOT_AUTOSAR_TARGET` | The model needs `SystemTargetFile = autosar.tlc`. This changes code generation; ask first. |
| `UNSAVED_CHANGES` | The user must save or discard their edits. Do not do it for them. |
| `BLOCK_NOT_FOUND` | Compare with the block names from `model-inspect`; a renamed block means the specification or the model is outdated. |
| `NOT_IN_SPEC` | The port keeps its current mapping. Ask whether the specification is incomplete. |
| `PORT_KIND_CONFLICT` | The port name exists with the other direction or another kind. |
| `BUS_PORT_NAME` | Port and element names of In/Out Bus Element blocks come from the block. Change its `PortName`/`Element` in the model after the user agrees, or fix the specification. |
| `SHARED_PORT` | Another block uses the same port and would lose its mapping. Add it to the specification. |
| `RUNNABLE_NAME_TAKEN` | Two runnables would share a name, e.g. when swapping names. Go through a temporary name in two runs. |
| `PERIOD_MISMATCH` | Fix the sample time in the model or the period in the specification; do not edit the event. |
| `NO_TIMING_EVENT` | The runnable is not periodic. In an export-function model the function-call Inport needs a sample time (not `-1`) before the default mapping is created; otherwise add the event in the AUTOSAR Dictionary. |
| `TRANSFER_NOT_FOUND` | Wrong path, or the Rate Transition block is not a valid IRV source (see below). |
| `PARAMETER_NOT_FOUND` | The parameter is unused, misspelled, or lives in the base workspace or a data dictionary. |
| `CALIBRATION_RULE` | Name and mapping disagree: `*_C` is a calibration, everything else is not. Ask whether the name or the mapping is wrong. |
| `MEASUREMENT_RULE` | A measurement needs a `*_MP` name and `ReadOnly`. |
| `ROLE_NEEDS_ARGUMENT` | The role depends on the parameter's **Argument** setting. Changing it changes the model interface; ask first. |
| `SOURCE_NOT_FOUND` | Wrong block path or port number, or a block that has no state. After adding blocks to a mapped model, `autosar.api.syncModel` may be needed. |
| `CALL_NOT_FOUND` | No mapped Function Caller or global Simulink Function has this name. |
| `NO_SIGNATURE` | The function is not mapped to an operation yet, so the arguments are unknown. Run `autosar.api.syncModel`, or create the operation first. |
| `INTERFACE_KIND_CONFLICT` | The interface path is already used by another interface type. |
| `SWADDRMETHOD_NOT_FOUND` | Add it to `swAddrMethods`, or fix the name. |
| `SWADDRMETHOD_CONFLICT` | The short name exists in another package or with another section type. |
| `NVRAM_NEEDS_PIM` | NVRAM properties need role `ArTypedPerInstanceMemory` and `needsNVRAMAccess`. |
| `READ_ONLY_INTERFACE` | The interface belongs to a package from the rules file; request the change from its owner. |
| `PLAN_INCOMPLETE` | Default mapping does not exist yet, so later changes are not listed. |
| `APPLY_FAILED` | Read the message and `validation.messages`; the model file was not changed. |

# Known validation failures

- *"Conflicting signal configuration ... outputs map to same signal"*: a virtual subsystem output and the block inside it are both mapped. Keep the inner one. `draftDataSpec` avoids this.
- *"must have the same number of inter-runnable variables as Rate Transition blocks"*: an IRV is left over. Remove it in the AUTOSAR Dictionary after the user confirms it is unused.
- *"Rate Transition block has invalid parameter settings"*: AUTOSAR needs data integrity **on** and deterministic transfer **off**. This changes timing behavior; let the user decide.
- *"The header file of the enumerated type ... must be set to 'Rte_Type.h'"*: fix the enumeration definition (`getHeaderFile`, or `HeaderFile` in `Simulink.defineIntEnumType`). The mapping is not the cause.
