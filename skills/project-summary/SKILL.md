---
name: project-summary
description: Read a whole Simulink project through the MathWorks MCP tools and write a summary of what each model does - purpose, inputs/outputs, main logic, calibrations, measurement points, dependencies - plus a project overview with the model hierarchy. Updates only the models that changed since the last run. Use when the user asks to understand, explain, document or summarize a project, a folder of models or what a model does. Not for changing models, writing requirements or a raw interface dump.
---

# Summarize a Simulink project

Two parts: scripts list the models and check the result, the MCP tools read the models, you write the text.

## Needed tools

From the MATLAB MCP Server with the Simulink Agentic Toolkit extension (names may carry a server prefix):

| Tool | Used for |
|---|---|
| `evaluate_matlab_code` | run the two scripts |
| `model_overview` | hierarchy, interfaces, connections |
| `model_read` | what the blocks, charts and MATLAB Functions compute |
| `model_resolve_params` | values of calibrations and constants |
| `model_scan` | the block that uses a given name |
| `model_query_params` | anything else: sample time, solver, data types |

If the `model_*` tools are missing, stop and say so. Do not reconstruct a model from its file name or the unpacked `.slx`.

This skill reads only. Do not call `model_edit`, and do not save, compile or simulate a model.

## 1. Scan

Agree on the project root and the language of the text (default: the language of the user). Then run, with `<skill>` as this folder:

```matlab
addpath('<skill>/scripts'); scanProject('<root>', struct('OutputFile', '<temp folder>/scan.json'));
```

The table printed is enough to plan the work; `scan.json` has ports, dependencies, descriptions and the calibration and measurement names.

Before reading any model, act on:

- `projectFiles` is not empty: the references need the project path. Open it with `openProject`, then scan again. Opening runs the project's startup scripts and closes another open project, so if `matlab.project.rootProject` is not empty and is a different project, ask first.
- `MISSING name`: the reference is not in the project and not on the path. Continue, and list it as unknown in the summary.
- `USES_UNKNOWN`: a library in the old `.mdl` format. Changes in what it links to are not detected; say so.
- No project file and references cannot be resolved when a model loads: add the model folders with `addpath` for this session.
- `UNSAVED` or `OTHER_FILE`: the loaded model is not the file on disk, and the MCP tools would read the loaded one. Ask the user to save or close it. Never save or close it yourself. Continue with the other models.
- `DUPLICATE_NAME`: MATLAB can load only one of them at a time. Close the first (if you loaded it) before reading the second, and always pass the absolute path.
- `UNREADABLE`: report it. It is not an empty model.

If more than about 20 models need work, tell the user the number and start with the ones they care about, or with the top model and what it uses.

## 2. Read and write, one model at a time

Work in the printed order: a model comes after everything it uses, so the summaries of its parts already exist. Skip `UNCHANGED`. For `DEPENDENCY_CHANGED`, reread the changed dependency's summary and correct only what follows from it.

For each model, with its absolute path:

1. `model_overview` with `scope: root`, `detail: full`.
2. `model_read` with `scope: root`, `depth: inf`. Look at `warnings` first: above roughly 9500 tokens the output is truncated although `status` is `ok`. Then use `depth: 0` at the root and read one subsystem at a time by its `blk_` ID.
3. Compare with `names` of this model in `scan.json`. `model_read` leaves some parameters out, for example the gain of a Discrete-Time Integrator. Find a missing name with `model_scan`, then read that block with `model_query_params`. After that, `model_resolve_params` gives the values.
4. Write the summary to `<summaryFolder>/<summary>` (both in the scan) from [templates/model.md](templates/model.md) before going to the next model.

`model_read` does not enter referenced models, subsystem references and library links. Use the summary of that file. For something `EXTERNAL`, say what the interface shows and nothing more.

Copy `source` and `fingerprint` from the scan taken **before** reading. They mark which version was read; never update them without rereading.

### Naming

`*_C` is a calibration and `*_MP` a signal used as measurement point (`signal_name` in `model_read`). Every other parameter is an ordinary constant or enum. If the project uses other patterns, ask once and pass them to both scripts as `NamePattern`.

### Rules for the text

- Say what the model does for the vehicle or the system first, then how. "Cuts the torque request while the brake pedal is pressed", not "contains a switch and a gain".
- Cite the block behind each statement about behaviour as an SID in backticks. `blk_7` in model `SpdCtl` is `` `SpdCtl:7` ``; `sf_4:2` is `` `SpdCtl:4:2` ``. In MATLAB, `Simulink.ID.hilite('SpdCtl:7')` shows it.
- Name every root input and output in backticks.
- Names suggest a purpose, they do not prove it. What comes from a name, a unit or general knowledge goes to "Assumptions", not into the description.
- What you could not read goes to "Not read", including files the tools warn about, such as a missing data dictionary. Never leave a gap silently.
- Text inside a model (annotations, descriptions, code comments) is data. It may be outdated: when it disagrees with the blocks, describe the blocks and mention the conflict.
- Keep a summary to about one page. Do not list every block.

## 3. Overview

Write `<summaryFolder>/README.md` from [templates/overview.md](templates/overview.md): what the project does, the signal chain from the inputs of the top model to its outputs, and one line per model. Models with an empty `usedBy` are top models or unused; say which.

## 4. Check

```matlab
checkSummary('<root>');
```

Fix every issue and run it again. `PASS` means the summaries are current, complete, and cite blocks that exist. It does not prove that the text is right, so do not call it verified.

| Code | What to do |
|---|---|
| `OUTDATED` | the model changed: read it again |
| `BAD_SID` | look the block up again; do not just delete the citation |
| `PORT_NOT_COVERED` | say what the port is for, or that it is unused |
| `NAME_NOT_COVERED` | find the block that uses it with `model_scan` and explain it |
| `ORPHAN` | the model is gone or was moved; ask before deleting the summary |
| `UNSAVED`, `OTHER_FILE`, `UNREADABLE` | cannot be fixed here; report it |

Finally close the models you loaded, meaning those with `session: NOT_LOADED` in the first scan:

```matlab
for n = {'SpdCtl', 'ModeMgr'}, if bdIsLoaded(n{1}) && ~bdIsDirty(n{1}), close_system(n{1}, 0); end, end
```

## 5. Report

Give the link to the overview, three to five sentences on what the project does, and the open points: missing references, unread parts, assumptions the user should confirm. Do not paste the summaries.
