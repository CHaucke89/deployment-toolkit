# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Windows PowerShell 5.1 WinForms app (one window, sidebar of eight pages) that sets up PCs for clinical study sites. It runs as `Install-Toolkit.ps1` or as `build\DeployToolkit.exe`, which PS2EXE builds from the same sources. `Profile-Editor.ps1` (`build\DeployToolkit-ProfileEditor.exe`) is the Setup page's profile editor on its own, loading only the files in `src\ProfileEditorLoadOrder.ps1`. `README.md` documents every page's behavior in detail; `USER-GUIDE.md` is the end-user guide with screenshots in `images\`.

## Commands

The app cannot run on Linux or in this container (`System.Windows.Forms` doesn't load in Linux `pwsh`). Use the `run-deployment-toolkit` skill in `.claude/skills/` for anything beyond the smoke test.

```bash
# Smoke test (~2 s, any pwsh): parses every .ps1, rejects PS7-only syntax, checks LoadOrder,
# tests the pure helpers and Get-ResponseCode, repeats the build's inlining step, and fails on
# variables the app reads but never assigns (misspelled control names).
pwsh -NoProfile -File .claude/skills/run-deployment-toolkit/smoke.ps1
```

Where the PSScriptAnalyzer module is installed, `smoke.ps1` also runs its 5.1 compatibility rules from `PSScriptAnalyzerSettings.psd1` (the PowerShell Gallery is blocked in the cloud container, so there it prints `SKIP`).

Pester 5 tests in `tests\` cover the UI-free helpers in `src\lib\` (`<File>.Tests.ps1` tests `src\lib\<File>.ps1`). Anything that writes files uses `$TestDrive`; nothing touches users, tasks or the registry. Pester can't be installed in the cloud container, so they run in CI (`screenshots.yml`, Windows PowerShell 5.1). On Windows:

```powershell
Install-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99 -Scope CurrentUser -Force -SkipPublisherCheck
Import-Module Pester -MaximumVersion 5.99; Invoke-Pester tests
```

Real-window checks run on GitHub's `windows-latest`: `.github/workflows/screenshots.yml` runs on any push touching `Install-Toolkit.ps1`, `Profile-Editor.ps1`, `src/**`, `tests/**` or the skill, runs the smoke test and Pester, drives the window with `driver.ps1` + `steps-default.ps1`, and prints PNGs as base64 in the log. Fetch them with `.claude/skills/run-deployment-toolkit/fetch-screenshots.sh <run-id>` (artifact downloads are blocked by the cloud proxy).

On Windows only:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Toolkit.ps1          # self-elevates
powershell -ExecutionPolicy Bypass -File .\Build-Toolkit-Exe.ps1 -NoPrompt   # -> build\DeployToolkit.exe
```

## Claude Code setup

- **Hooks** (`.claude/settings.json`, need `pwsh`). After an Edit/Write to a `.ps1`, `hooks/smoke-on-edit.ps1` runs the smoke test and hands FAIL lines back. Before `git`/`gh` commands, `hooks/check-attribution.ps1` blocks commit messages and PR bodies with attribution beyond `Assisted-by: Claude`. The `attribution` setting makes that trailer the default.
- **Skills.** `/open-pr` (commit, push, draft PR the REST way) is user-only.
- **Agent.** `pre-push-reviewer` reviews a branch before it is pushed.
- **MCP.** `.mcp.json` adds `microsoft-learn` for WinForms, Windows Update Agent, BitLocker and MDM docs.

## Architecture

- **Entry and loading.** `Install-Toolkit.ps1` handles params, exe-vs-script detection (`$isExe`, `$scriptDir`), self-elevation, then dot-sources every file listed in `src\LoadOrder.ps1` into one shared script scope and calls `$form.ShowDialog()`. All `src\` files share variables and functions; there are no modules.
- **Build inlining.** `Build-Toolkit-Exe.ps1` replaces the block between `# __SOURCES_BEGIN__` and `# __SOURCES_END__` with the contents of each `LoadOrder.ps1` file, and replaces `$EmbeddedCsv = $null # __EMBEDDED_CSV__` with a sponsors.csv snapshot. `Profile-Editor.ps1` has the same markers and is built the same way. Keep those marker lines intact, and keep `[void]$form.ShowDialog()` as the entry script's last statement block (`driver.ps1` cuts there).
- **Load order matters.** `lib\` (no UI) loads first, then `ui\MainWindow.ps1` (form, `$tabs`, layout helpers), `ui\Progress.ps1`, `ui\Theme.ps1`, `ui\ProfileEditor.ps1` (the Setup page's site profile form), then `tabs\*.ps1`, and `ui\Shell.ps1` last. The order of `tabs\` entries is the sidebar order. A new file must be added to `LoadOrder.ps1` or it is missing from both the script and the exe.
- **Pages.** Each `tabs\X.ps1` calls `New-Page 'Name' <MDL2 glyph>`, builds its controls with the `MainWindow.ps1` helpers (`New-Section`, `New-Label`, `New-Button -Primary`, `New-TextBox`, `Set-EnterButton`) against `$script:PageSize`/`$script:PageWidth`, and wires handlers. Pages are still `TabPage`s in a `TabControl` whose strip `Shell.ps1` hides; the sidebar sets `$tabs.SelectedTab`, so tabs refresh in `SelectedIndexChanged` handlers.
- **DPI scaling.** The process is DPI aware (`ui\MainWindow.ps1` calls `SetProcessDPIAware` before any window), so it draws at the screen's real resolution. Layout numbers are 100% (96 DPI) pixels: the helpers scale them, and code that sets `Location`/`Size`/offsets itself uses `New-Point`, `New-Size` or `Get-Scaled`. Sizes read from controls (`PreferredWidth`, `Right`, `Bounds`) are already screen pixels: never pass one to a helper without `Get-Unscaled`, and never add an unscaled literal to one. Fonts come from `New-UiFont`. `DEPLOYTOOLKIT_UI_SCALE=1.5` fakes a 150% display (fonts included); `screenshots.yml` runs `steps-scale.ps1` with it and fails on controls that spill past their parent (`SPILL`).
- **Theme.** Colors come only from `$script:Theme` (`ui\Theme.ps1`, Light/Dark palettes, saved to `ProgramData\DeploymentToolkit\settings.json`). Use `Set-StatusLabel $label $text 'Good'|'Warn'|'Bad'` for status text and `Set-Role` for other non-default colors; never hard-code `Color::Red` etc. Controls created after load need `Set-ControlTheme`.
- **Long work.** Work that must not freeze the window (Windows Update, the release check, the pre-flight check, MDM enrollment, the Summary refresh, the Capture trainer sign-in (`lib\CaptureSignIn.ps1`, UI Automation in a separate `powershell.exe`), and the LogMeIn, Scripts and Capture installs) uses `Start-BackgroundTask` (`ui\Background.ps1`): its own runspace, a synchronized `-State`, and `-OnTick`/`-OnDone` on the UI thread. Mark installs with `-Installer -Name` and call `Test-InstallerFree` first (Windows runs one installer at a time). The `CapturePipe` response-code server has its own runspace and timer. The USB scan, cleanup and Set Site IDs still block with `Enter-Busy`/`Exit-Busy` and `Invoke-WithProgress` (`ui\Progress.ps1`).
- **Logging.** `Write-Log` (`lib\Log.ps1`) appends to `C:\ProgramData\DeploymentToolkit\Logs\DeployToolkit.log` and never throws. `Show-Message` logs and shows a message box. Pass passwords via `-Secret` so they are written as `****`.
- **Versioning.** Without `-Version`, the build uses `git describe` on the newest `v*` tag (`v1.0.0` + 5 commits -> `1.0.0.5`, shown as `v1.0.0+5`); untagged is `0.0.0.0`, shown as `dev`. CI checks out with `fetch-depth: 0` for this.
- **CI.** `build.yml` builds an unsigned `DeployToolkit.exe` with no sponsor list on every push.
- **Secret scan.** `secret-scan.yml` runs gitleaks (default rules plus `.gitleaks.toml`'s `sponsors.csv` path rule) over the full history on every push, with `--redact`. A false positive goes in an `[allowlist]` in `.gitleaks.toml`, never a weaker scan.

## Rules that bite

- **Target Windows PowerShell 5.1.** No `? :`, `??`, `??=`, `&&`/`||` (smoke.ps1 catches these). In 5.1, `-Exclude`/`-Include` are ignored with `-LiteralPath`: filter by name with `Where-Object` instead. Native stderr becomes an error under `$ErrorActionPreference = 'Stop'`.
- **Never delete `Registered_Users.sdf`.** Cleanup (`lib\CaptureCleanup.ps1`) protects it via `$script:CaptureProtectedFiles`; Set Site IDs only copies it to versions that lack one. Users are deleted only by the Users page's Delete button.
- **`sponsors.csv` is sensitive client data** and is git-ignored. It must never be committed, printed in CI logs or uploaded as anything but the exe.
- **The driver clicks for real.** `driver.ps1` renames computers, creates users and installs updates on its machine. Only run it on a throwaway CI runner.
- **Screenshots use placeholder data.** Guide shots (`images\`) are retaken in the dark theme with `steps-guide.ps1` (`gh workflow run screenshots.yml --ref <branch> -f steps=.claude/skills/run-deployment-toolkit/steps-guide.ps1`).
- **Response code.** `Get-ResponseCode` in `tabs\Capture.ps1` is a placeholder in this public copy; the real formula stays private.

## Commits and PRs

- Commit messages end with exactly `Assisted-by: Claude`. No `Co-Authored-By` or `Claude-Session` lines.
- PR descriptions are a short list of what changed: no attribution lines, thread links, "Generated with Claude Code" footer, or how-to steps.
- `gh pr create` fails in cloud sessions (GraphQL blocked); use `gh api repos/CHaucke89/deployment-toolkit/pulls -F draft=true ...`.
- Comments are sparse and short; match the existing style.
