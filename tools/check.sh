#!/usr/bin/env bash
# Tier 0 static checks: StyLua formatting, Selene lint, luau-lsp type checking,
# the asset manifest (docs/ASSETS.md), actionlint and zizmor (installed by
# tools/bootstrap-agent.sh) over .github, and the guards of tools/guard.luau
# (plan sections 2.1, 2.4 and 4).
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/build/bin:$PATH" # where tools/bootstrap-agent.sh installs

defs="$(tools/roblox-types.sh)" # Roblox API types for the installed luau-lsp

# luau-lsp 1.71.0 made Luau's new type solver the default. The code is typed
# for the old one, so every analysis names it; remove the flag to migrate.
analyze() {
	luau-lsp analyze --flag:LuauSolverV2=false "$@"
}

echo "== actionlint"
actionlint

echo "== zizmor"
# Online audits (impostor commits, known-vulnerable actions) need GitHub's API,
# so they run in CI, where GH_TOKEN is set; locally only the offline audits run.
# Accepted findings are listed, each with its reason, in .github/zizmor.yml.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
	zizmor --persona=auditor .github
else
	zizmor --persona=auditor --offline .github
fi

echo "== StyLua"
stylua --check src tests tools

echo "== Assets: the manifest, and every rbxassetid:// in src/ is in it"
lune run tools/check-assets

echo "== Selene"
# Both configs use the committed roblox.yml in the working directory.
if [ ! -f roblox.yml ]; then
	echo "error: roblox.yml (Selene's Roblox standard library) is missing; see docs/MAINTENANCE.md" >&2
	exit 1
fi
selene src tests tools # selene.toml excludes tests/engine, which has its own config
selene --config tests/engine/selene.toml tests/engine # engine.yml declares the names the runner injects

echo "== luau-lsp: src (Roblox)"
rojo sourcemap default.project.json -o build/sourcemap.json
analyze --platform=roblox --sourcemap=build/sourcemap.json --definitions=@roblox="$defs" src

echo "== luau-lsp: tests/studio (Roblox, tier 3 scripts run by hand in Studio)"
analyze --platform=roblox --definitions=@roblox="$defs" tests/studio

echo "== luau-lsp: tests/engine (Roblox, with the names the runner injects)"
analyze --platform=roblox --definitions=@roblox="$defs" \
	--definitions=@engine=tests/engine/globals.d.luau --ignore="**/*.d.luau" tests/engine

echo "== luau-lsp: tests/lune and tools (Lune)"
lune_version="$(lune --version | cut -d' ' -f2)"
if ! grep -q "typedefs/$lune_version/" .luaurc; then
	echo "error: the @lune alias in .luaurc must point at the typedefs of lune $lune_version" >&2
	exit 1
fi
lune setup >/dev/null # writes the @lune type definitions that .luaurc points at
analyze --platform=standard tests/lune tools

echo "== Content schema (derived from docs/GLOSSARY.md)"
lune run tools/guard schema

echo "== Purity: src/core and src/content"
lune run tools/guard purity

echo "== No external links in any text under src/"
lune run tools/guard links

echo "== Compliance: no surname under src/, assets/ or docs/store/; no web address in the store page kit; nothing to buy or type"
lune run tools/guard names
lune run tools/guard store-links
lune run tools/guard purchases-and-text

echo "== Coverage guards: a spec per core module, glossary names in specs, a Walkthrough per Chapter"
lune run tools/guard coverage

echo "== Mac runner: no workflow with a self-hosted job starts from a pull request"
lune run tools/guard mac-workflows

echo "== Mutation check: every canned fault still applies (the nightly job runs them)"
lune run tools/guard faults
