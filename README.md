# MATLAB AUTOSAR Skills

Agent skills for Simulink and Classic AUTOSAR work. Each folder in `skills/` is self-contained: `SKILL.md` tells the agent what to do, the MATLAB scripts do the work and return JSON.

| Skill | Purpose |
|---|---|
| [model-inspect](skills/model-inspect/SKILL.md) | Read-only model report |
| [autosar-mapping](skills/autosar-mapping/SKILL.md) | Preview and apply an AUTOSAR mapping specification: ports, runnables, IRVs, calibration, measurement, data stores, function calls, code settings. `init` reads the model, asks for the conventions and writes the specification |

## Install

Copy the folders from `skills/` into the agent's skill directory (Claude Code: `.claude/skills/` in the project). Then replace the example naming patterns in `autosar-mapping/rules/autosar_rules.json`.

The scripts run offline. Requires MATLAB, Simulink and, for AUTOSAR, AUTOSAR Blockset. Tested on R2024a.

## Test

```
matlab -batch "addpath('tests'); runSkillTests"
```

`tGeneratedArtifacts` and `tGeneratedData` also need Embedded Coder.

## License

[MIT](LICENSE)
