---
name: haawking-dev-env
description: Identify Haawking Eclipse projects, select registered local toolchains, check dependencies, build offline and diagnose build failures. Use for Haawking environment and build tasks; hardware download and live debugging are outside this tool's scope.
---

# Haawking Dev Env

Read `installation.local.json` beside this installed skill to find `environmentRoot`. It points to one shared tool package, not a per-project script copy. If the binding is absent or stale, report it; the source `skill/` directory is an installation template.

For a Haawking task, use the actual project root supplied by the user or current workspace. Invoke the shared `scripts/inspect-project.ps1 -ProjectRoot <root>` to discover chip, configurations and `.agent/environment.json`. Do not use old Debug output as current configuration or silently select the newest IDE.

For builds, invoke shared `scripts/build-project.ps1 -ProjectRoot <root>` using PowerShell 7. It checks the environment internally. For diagnosis without compilation, use `check-environment.ps1`. Missing binding returns `NeedSelection`; resolve with the user or an already explicit instruction, then save only `schemaVersion`, `toolchain` and `configuration` in the project binding. Explicit parameters can select an unbound project; they cannot override an existing conflicting binding.

Use the returned JSON. A successful isolated build has fresh artifact paths, hashes, source snapshot and logs. Report actual compiler warning counts separately from IDE manifest diagnostics; read relevant log passages when something fails. ELF source paths refer to the snapshot. Build success is not hardware verification.

Normal tasks reuse established context; repeat checks when configuration, installation or project changes. The build script always checks again. Do not install another compiler, alter global PATH or execution policy, or start GDB/OpenOCD to solve an offline build error. Read shared `docs/troubleshooting.md` only for the failure at hand. Ordinary source editing does not require a build or environment-wide scan unless useful for the user's task.
