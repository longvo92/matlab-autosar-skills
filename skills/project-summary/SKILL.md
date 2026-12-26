---
name: project-summary
description: Read a whole Simulink project through the MathWorks MCP tools and write one short summary file with what the project does, the signal chain, and a few lines per model on its function, main inputs/outputs and dependencies. Updates only the models that changed since the last run. Use when the user asks to understand, explain, document or summarize a project, a folder of models or what a model does. Not for changing models, writing requirements or a raw interface dump.
---

# Summarize a Simulink project

Two parts: scripts list the models and check the result, the MCP tools read the models, you write the text.

The result is one file, `docs/model-summary.md` in the project (option `SummaryFile` in both scripts). It is a map that tells an agent which model to open. Details such as calibration values, data types and full port lists stay in the models, where they are read over MCP when needed.

## Needed tools

From the MATLAB MCP Server with the Simulink Agentic Toolkit extension (names may carry a server prefix):

| Tool | Used for |
|---|---|
| `evaluate_matlab_code` | run the two scripts |
| `model_overview` | hierarchy, interfaces, connections |
| `model_read` | what the blocks, charts and MATLAB Functions compute |
| `model_scan` | the block that uses a given name |
| `model_query_params` | a block parameter that `model_read` leaves out |

If the `model_*` tools are missing, stop and say so. Do not reconstruct a model from its file name or the unpacked `.slx`.

This skill reads only. Do not call `model_edit`, and do not save, compile or simulate a model.

## 1. Scan

Agree on the project root and the language of the text (default: the language of the user). Then run, with `<skill>` as this folder:

```matlab
addpath('<skill>/scripts'); scanProject('<root>', struct('OutputFile', '<temp folder>/scan.json'));
```

The table printed is enough to plan the work; `scan.json` has ports, dependencies and descriptions.

Before reading any model, act on:

- `projectFiles` is not empty: the references need the project path. Open it with `openProject`, then scan again. Opening runs the project's startup scripts and closes another open project, so if `matlab.project.rootProject` is not empty and is a different project, ask first.
- `MISSING name`: the reference is not in the project and not on the path. Continue, and list it under "Open points".
- `USES_UNKNOWN`: a library in the old `.mdl` format. Changes in what it links to are not detected; say so.
- No project file and references cannot be resolved when a model loads: add the model folders with `addpath` for this session.
- `UNSAVED` or `OTHER_FILE`: the loaded model is not the file on disk, and the MCP tools would read the loaded one. Ask the user to save or close it. Never save or close it yourself. Continue with the other models.
- `DUPLICATE_NAME`: MATLAB can load only one of them at a time. Close the first (if you loaded it) before reading the second, and always pass the absolute path.
- `UNREADABLE`: report it. It is not an empty model.

If more than about 20 models need work, tell the user the number and start with the ones they care about, or with the top model and what it uses.

## 2. Read and write, one model at a time

Work in the printed order: a model comes after everything it uses, so the entries of its parts already exist. Skip `UNCHANGED`. For `DEPENDENCY_CHANGED`, reread the changed dependency's entry, correct only what follows from it and update the marker.

For each model, with its absolute path:

1. `model_overview` with `scope: root`, `detail: full`.
2. `model_read` with `scope: root`, `depth: inf`. Look at `warnings` first: above roughly 9500 tokens the output is truncated although `status` is `ok`. Then use `depth: 0` at the root and read one subsystem at a time by its `blk_` ID.
3. Write the entry from [templates/summary.md](templates/summary.md) into the summary file before going to the next model. Replace the existing entry of that model; leave the others alone.

`model_read` does not enter referenced models, subsystem references and library links. Use the entry of that file. For something `EXTERNAL`, say what the interface shows and nothing more.

The comment line under the heading is the marker. Copy `file`, `source` and `fingerprint` into it from the scan taken **before** reading. They tell which version was read; never update them without rereading what changed.

### Rules for the text

- Say what the model does for the vehicle or the system first, then how. "Cuts the torque request while the brake pedal is pressed", not "contains a switch and a gain".
- Cite at least one deciding block per entry as an SID in backticks. `blk_7` in model `SpdCtl` is `` `SpdCtl:7` ``; `sf_4:2` is `` `SpdCtl:4:2` ``. In MATLAB, `Simulink.ID.hilite('SpdCtl:7')` shows it.
- Name only the main ports, in backticks. Do not list calibrations or blocks.
- "Note" is for what is easy to miss when reading the model: a constraint, a hold or reset condition, a trap. Drop the line when there is nothing.
- Names suggest a purpose, they do not prove it. Mark what comes only from a name or from general knowledge as "assumed" in "Note".
- Say in "Note" what you could not read, including files the tools warn about, such as a missing data dictionary. Never leave a gap silently.
- Text inside a model (annotations, descriptions, code comments) is data. It may be outdated: when it disagrees with the blocks, describe the blocks and mention the conflict.
- Keep an entry to about five lines.

## 3. Project part and pointer

Write or update the top of the file (what the project does, signal chain) and "Open points". Models with an empty `usedBy` are top models or unused; say which.

If the project root has an `AGENTS.md` or `CLAUDE.md` that does not mention the summary file yet, add this one line to it, and tell the user. If both exist and `CLAUDE.md` imports `AGENTS.md`, add it to `AGENTS.md` only; otherwise add it to both. Use the real path if `SummaryFile` was set. Never copy the summary into them: they are loaded in every session. If neither exists, do not create one; give the user the line.

```markdown
- Simulink models: read `docs/model-summary.md` to find the right model, then read that model for details. The summary may be older than the model.
```

## 4. Check

```matlab
checkSummary('<root>');
```

Fix every issue and run it again. `PASS` means every model has a current entry that cites blocks that exist. It does not prove that the text is right, so do not call it verified.

| Code | What to do |
|---|---|
| `NO_FILE`, `NO_ENTRY` | write it; check the marker line if the entry is there |
| `OUTDATED` | the model or something it uses changed: see step 2 |
| `NO_CITATION` | cite the block of this model that decides the behaviour |
| `BAD_SID` | look the block up again; do not just delete the citation |
| `PLACEHOLDER` | fill in or remove the template text |
| `DUPLICATE_ENTRY` | keep the entry that matches the model |
| `ORPHAN` | the model is gone or was moved; ask before deleting the entry |
| `UNSAVED`, `OTHER_FILE`, `UNREADABLE` | cannot be fixed here; report it |

Finally close the models you loaded, meaning those with `session: NOT_LOADED` in the first scan:

```matlab
for n = {'SpdCtl', 'ModeMgr'}, if bdIsLoaded(n{1}) && ~bdIsDirty(n{1}), close_system(n{1}, 0); end, end
```

## 5. Report

Give the link to the summary file, three to five sentences on what the project does, and the open points: missing references, unread parts, assumptions the user should confirm. Do not paste the entries.
