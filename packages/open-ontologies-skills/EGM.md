# open-ontologies-skills

## Overview

Skill bundle packaging open-ontologies' agent skill (`skills/ontology-engineering/`) as a Claude Code plugin directory via `toolboxLib.buildSkillBundle`. It has no `data.json` of its own.

## Interface

- `default.nix`: `toolboxLib.buildSkillBundle { name = "open-ontologies-skills"; dataPath = ../open-ontologies/data.json; }`; stamp `kind = "skill-bundle"`.
- Versions and default: those of [open-ontologies](../open-ontologies/EGM.md); see `packages/open-ontologies/data.json`.
- Output: `.claude-plugin/plugin.json` (synthesized `{ name, skills }`) plus the skill directories; `passthru.skills` is the flattened view.
- The skill drives the MCP tools of `open-ontologies serve` (stdio); register that server alongside it.

## Invariants

- The source pin (`owner`, `repo`, `rev`, `sha256`) comes from `packages/open-ontologies/data.json`, so the skill and server never describe different versions.
- `fromClaudePlugin` is false: upstream's `.claude-plugin/plugin.json` lists no `skills`, so the builder includes every `skills/**/SKILL.md` directory and synthesizes the manifest. The root `SKILL.md` is a registry listing and is left out.

## Side Effects

- Build time only: fixed-output fetch of the pinned GitHub commit.

## Verification

Run from the repository root:

```bash
nix build --no-link .#open-ontologies-skills.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
