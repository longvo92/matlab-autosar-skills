---
name: model-inspect
description: Read-only inspection of a Simulink model (.slx/.mdl) that returns structured JSON - root interface, data types, sample times, solver and target settings, subsystems, dependencies and the current AUTOSAR mapping. Use when the user asks what a model contains, needs an interface list, or before changing, mapping, reviewing or documenting a model. Not for changing a model.
---

# Inspect a Simulink model

Get facts from the script instead of guessing from block names or unpacking the `.slx`.

## Run

Needs MATLAB with Simulink. Replace `<skill>` with this folder.

```
matlab -batch "addpath('<skill>/scripts'); inspectModel('path/Model.slx', struct('OutputFile','Model.json'));"
```

In an open MATLAB session, call `inspectModel` directly. A model that is already loaded is inspected as it is in memory, including unsaved edits (`model.dirty`).

Add `'Compile', true` when resolved types, dimensions or rates are needed (`Inherit: auto`, `-1`). It takes longer and needs the model's data (dictionary or init script) to be available.

If the model needs a project or init script, open or run it first, in the same MATLAB session.

## Read the result

- `status: OK`: every section was read.
- `status: PARTIAL`: see `sectionErrors`. A failed section is **unknown**, not empty. Say so.
- `compiled.state: NOT_RUN`: types and rates are the values typed in the dialogs, not resolved ones.
- `autosar.state`: `NOT_AUTOSAR_TARGET`, `NOT_MAPPED` or `MAPPED`.
- `autosar` also lists function callers, parameters, signals, states and data stores with their mapping role. `Auto` means the code generator decides.
- `dependencies.usesBaseWorkspace: true`: the model may depend on variables that are not in the repository.

Library links are listed in `subsystems[].libraryBlock`; their contents are not inspected. Referenced models are listed by name; inspect each one separately.

## Report

Answer the question asked first. Then list only what matters: interface table, unresolved types, unsaved changes, failed sections. Do not paste the whole JSON.
