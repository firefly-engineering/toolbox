{ pkgs, lib, toolbox, toolboxLib }:

# Blood's agent skill (`skills/blood/`: SKILL.md, references and examples),
# packaged as a Claude Code plugin directory.
#
# The source pin is read from `packages/blood/data.json`, the file that pins the
# compiler, so the skill never describes a different version: the language has no
# backward compatibility before 1.0.
#
# Upstream ships no `.claude-plugin/plugin.json`, so `fromClaudePlugin` stays
# false: the builder discovers `skills/*/SKILL.md` and synthesizes the manifest.
toolboxLib.buildSkillBundle {
  inherit pkgs;
  name = "blood-skills";
  dataPath = ../blood/data.json;
}
