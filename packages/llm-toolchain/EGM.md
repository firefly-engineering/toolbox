# llm-toolchain

## Overview

LLM/agent toolchain (CLIs, MCP servers and Claude Code skill bundles) assembled with `toolboxLib.buildToolchain`.
Source: `default.nix` (builder) and `data.json` (version metadata).

## Interface

- Registry entry `toolbox.llm-toolchain` (stamp `kind = "toolchain"`, `components` per version). Versions, default and component pins: see `data.json`.
- Builder: `toolboxLib.buildToolchain { inherit toolbox pkgs; name = "llm-toolchain"; dataPath = ./data.json; }`; no custom Nix logic.
- Because it holds several skill bundles, the output is itself a plugin directory with a synthesized `{ name, skills }` manifest and a flattened `passthru.skills`.

## Invariants

- Every component key is a toolbox package name and every pin is a version key in that package's `data.json`; `nix flake check` fails otherwise. `code-review-graph-skills`, `open-ontologies-skills` and `open-ontologies-checkers` have no `data.json` of their own, so their pins are version keys of `packages/code-review-graph/data.json` (the first) and `packages/open-ontologies/data.json` (the other two).
- Versions are integer strings; a new composition is a new version key, existing ones are never edited.
- Available systems are the intersection of the components' `meta.platforms`.
- A skill name shipped by two component bundles fails the build.

## Side Effects

- None of its own: builds only symlink farms over component derivations, whose fetches are fixed-output.

## Verification

Run from the repository root:

```bash
nix build --no-link .#llm-toolchain.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```

The flake exposes only x86_64-linux, aarch64-linux and aarch64-darwin.
