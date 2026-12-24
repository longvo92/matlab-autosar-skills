---
model: {{name}}
file: {{file}}
source: {{source}}
fingerprint: {{fingerprint}}
---

# {{name}}

{{Two or three sentences: what the model does and when it matters.}}

Used by: {{models, or "nothing in this project"}}. Uses: {{links to the summaries, or "nothing"}}.

## Interface

| Port | Direction | Meaning |
|---|---|---|
| `{{port}}` | in | {{meaning, unit if the model states it}} |

## How it works

1. {{Step from input to output, with the block behind it, e.g. `Model:7`.}}

## Calibrations

| Name | Value | Effect |
|---|---|---|
| `{{Name_C}}` | {{value}} | {{what changes when it goes up}} |

## Measurement points

| Signal | Source | Meaning |
|---|---|---|
| `{{Name_MP}}` | {{`Model:7`}} | {{meaning}} |

## Assumptions

- {{What was concluded from a name only, or "None".}}

## Not read

- {{Missing reference, external library, protected model, or "Nothing".}}
