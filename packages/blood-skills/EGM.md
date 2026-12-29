# blood-skills

## Overview

Skill bundle packaging Blood's agent skill (`skills/blood/`: `SKILL.md`, references and examples) as a Claude Code plugin directory via `toolboxLib.buildSkillBundle`. It has no `data.json` of its own.

## Interface

- `default.nix`: `toolboxLib.buildSkillBundle { name = "blood-skills"; dataPath = ../blood/data.json; }`; stamp `kind = "skill-bundle"`.
- Versions and default: those of [blood](../blood/EGM.md); see `packages/blood/data.json`.
- Output: `.claude-plugin/plugin.json` (synthesized `{ name, skills }`) plus the skill directories; `passthru.skills` is the flattened one-folder-per-skill view.

## Invariants

- The source pin (`owner`, `repo`, `rev`, `sha256`) comes from `packages/blood/data.json`, so the skill describes the same version as the compiler. This matters because the language has no backward compatibility before 1.0.
- `fromClaudePlugin` is false: upstream ships no `.claude-plugin/plugin.json`, so every directory under `skills/` that holds a `SKILL.md` is included.

## Side Effects

- Build time only: fixed-output fetch of the pinned GitHub commit.

## Verification

Run from the repository root:

```bash
nix build --no-link .#blood-skills.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
