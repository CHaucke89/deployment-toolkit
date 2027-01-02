# Deployment Toolkit

[![Build](https://github.com/CHaucke89/deployment-toolkit/actions/workflows/build.yml/badge.svg)](https://github.com/CHaucke89/deployment-toolkit/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="images/01-setup.png" width="500" alt="Deployment Toolkit showing the Setup page in the dark theme">
</p>

Windows deployment toolkit for common machine-setup tasks in one GUI:

- Run a whole site setup from a site profile (`<computer name>.json`, e.g. `ABC123X045-1.json`) with **Run All**, which restarts mid-run and carries on after sign-in. Profiles are made in a form in the toolkit or in the standalone `DeployToolkit-ProfileEditor.exe`.
- Rename the computer, set the `Site Photographer` password, set the time zone and sync the clock, and check for and install Windows updates.
- Create, reset and delete SSCT site users, and create the `SharedAdmin` account.
- Install LogMeIn using a sponsor-specific Deploy ID from a CSV file, enroll in Resolve MDM, and manage the helper scripts.
- Find and run Capture `setup.exe` installers from USB drives, or browse to one anywhere else.
- Clean Capture site databases, set Site IDs, and force SSCT users to change passwords.
- Check the machine's status and save a QC report, with status dots in the sidebar and a pre-flight check in the header.

The toolkit can run as a PowerShell script or as a packaged executable (`DeployToolkit.exe`). Long jobs (installs, Windows Update, status checks) run in the background, so the window stays usable. For how to use each page, see the [User Guide](USER-GUIDE.md).

This is a public, generic copy of a private repository. Company and product names, client data (the sponsor list), the response code calculation, code signing and releases are left out; screenshots use placeholder data.

## Project Files

- `Install-Toolkit.ps1`: Entry point (startup, elevation, loads `src\`).
- `src\LoadOrder.ps1`: Ordered list of source files to load (also used by the build).
- `Profile-Editor.ps1` and `src\ProfileEditorLoadOrder.ps1`: The standalone site profile editor (`DeployToolkit-ProfileEditor.exe`), built from the same `src\` files as the Setup page's editor.
- `src\lib\`: UI-free helpers (validation, sponsor CSV, USB discovery, Capture cleanup and sign-in, local users, status and pre-flight checks, site profiles and the Setup run, restart/reopen, update check, logging).
- `src\ui\`: Main window and layout helpers, sidebar/header/status bar (`Shell.ps1`), shared progress/message helpers, background tasks, the light/dark theme and the site profile editor.
- `src\tabs\`: One file per page (Setup, Computer, Remote Access, Capture, Users, Cleanup Tool, Summary, Scripts).
- `tests\`: Pester 5 tests for the `src\lib\` helpers (run in CI by `screenshots.yml`).
- `USER-GUIDE.md`: User guide for each page, with screenshots in `images\`.
- `Build-Toolkit-Exe.ps1`: Inlines `src\` into each entry script and builds `DeployToolkit.exe` and `DeployToolkit-ProfileEditor.exe` using PS2EXE.
- `assets\toolkit.ico`: Icon embedded into the EXE (file icon, window and taskbar). Required by the build.
- `LICENSE`: MIT License.
- `build_bypass.cmd`: Convenience wrapper to run the build script with execution policy bypass (run it from the repo folder).
- `.github/workflows/build.yml`: Builds EXE on every push and uploads it as an artifact.
- `.github/workflows/secret-scan.yml`: Scans the full git history for secrets with gitleaks on every push (`.gitleaks.toml` adds a rule for `sponsors.csv`).

## Requirements

### Runtime (using the script or EXE)

- Windows with Windows PowerShell 5.1 (required: the Computer, Users and Cleanup Tool pages use the `LocalAccounts` cmdlets such as `Set-LocalUser` / `Get-LocalGroupMember`).
- Administrator rights. The script relaunches itself elevated; the EXE asks for admin through UAC when it starts.
- Network access to download LogMeIn MSI.
- Optional: `sponsors.csv` next to script/EXE (needed for LogMeIn on the Remote Access page unless one was embedded at build time).
- Optional: a `Scripts` folder next to script/EXE for the helper scripts and Resolve MDM (see [Scripts Folder](#scripts-folder)).
- Optional: a site profile (`<computer name>.json`) next to script/EXE or at the root of a USB drive, for the Setup page (see [Setup Page](#setup-page)).

### Local EXE Build

- Windows PowerShell.
- Internet access to install `ps2exe` from PSGallery (first build only).
- `assets\toolkit.ico` present (it is committed; the build fails without it).

## CSV Format

The sponsor file must be named `sponsors.csv` and contain headers:

```csv
Sponsor,DeployID
My Sponsor,123456789
Another Sponsor,987654321
```

Behavior:

- If `sponsors.csv` exists beside the script/EXE, it is used.
- If missing, the EXE can fall back to an embedded CSV snapshot created at build time. A local build asks for the CSV to embed with a file dialog (console prompt if no dialog can be shown); Cancel or a blank answer builds without one. `sponsors.csv` is git-ignored and CI builds never prompt and build without one.

## Scripts Folder

The Scripts page (helper scripts) and the Remote Access page (Resolve MDM) use these files. They are not in this repo. The toolkit looks in a `Scripts` folder next to the script/EXE first, then in `C:\tools\Setup_Tool\Scripts` (the old Setup Tool location). Buttons are greyed out when a file is missing.

```text
Scripts\
  Reboot Script\wtrbt.bat
  bginfo\bginfosetup.bat
  WindowsUpdate\WindowsUpdate\WindowsUpdate.bat
  ResolveMDM\Provisioning.ppkg
```

## Run the Toolkit (Script)

From PowerShell in this folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Toolkit.ps1
```

Optional parameters:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Toolkit.ps1 -CsvPath .\sponsors.csv -SilentArgs '/S /v/qn'
```

Notes:

- The script self-elevates to admin when needed.
- The custom window/taskbar icon only appears in the EXE; the script shows the standard PowerShell icon.
- Capture installers run with the silent switches `/S /v/qn`. Pass `-SilentArgs` when running the script to override them.
- `-StartPage 'Computer'` (any sidebar page name) opens the toolkit on that page. The toolkit uses it to reopen itself after a restart.

## Build EXE Locally

Option 1:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build-Toolkit-Exe.ps1
```

Option 2:

```cmd
build_bypass.cmd
```

Skip the prompt by passing the CSV, or build without one:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build-Toolkit-Exe.ps1 -SponsorsPath C:\path\to\sponsors.csv
powershell -ExecutionPolicy Bypass -File .\Build-Toolkit-Exe.ps1 -NoPrompt
```

The EXE's version comes from the newest `v*` git tag plus the commits since it (`v1.0.0` with 5 newer commits becomes `1.0.0.5`, shown as `v1.0.0+5` in the window header). Without git or tags it is `0.0.0.0`, shown as `dev`. Pass `-Version` to set it yourself (a leading `v` is dropped and missing parts become `0`):

```powershell
powershell -ExecutionPolicy Bypass -File .\Build-Toolkit-Exe.ps1 -Version v1.2.0
```

What the build does:

1. Installs `ps2exe` if it is missing.
2. Inlines the `src\` files (in `src\LoadOrder.ps1` order) into a temporary copy of `Install-Toolkit.ps1`.
3. Embeds the chosen sponsor CSV as a fallback (prompted for, or `-SponsorsPath`; skipped with `-NoPrompt`, `-NonInteractive` or when `CI` is set).
4. Runs PS2EXE with `assets\toolkit.ico` as the icon, a UAC admin manifest, no console window, and the chosen version.

Output:

- `build\DeployToolkit.exe`
- `build\DeployToolkit-ProfileEditor.exe` (the standalone profile editor; same steps, without the admin manifest)

## GitHub Actions

### Push Build Workflow

Workflow: `.github/workflows/build.yml`

- Trigger: every push (plus manual dispatch).
- Runner: `windows-latest`.
- Action: runs `Build-Toolkit-Exe.ps1` (versioned from the latest tag, for example `v1.0.0+5`), without a sponsor list or signing.
- Artifacts: `DeployToolkit.exe` and `DeployToolkit-ProfileEditor.exe` (each uploaded as the exe itself, not a zip).

### Secret Scan Workflow

Workflow: `.github/workflows/secret-scan.yml`

- Trigger: every push (plus manual dispatch).
- Runner: `ubuntu-latest`.
- Action: runs gitleaks with its default rules over every commit, with findings redacted in the log. `.gitleaks.toml` also fails the scan when any `sponsors.csv` is committed.

## How the Toolkit Works

### Setup Page

The first page. It reads a site profile and lists each step the profile asks for with **DONE** or **TO DO** for this computer. The page checks again each time it is opened.

- Finding a profile: it looks in the toolkit's folder, then in the root of a USB drive. Profiles are saved as the computer name (`ABC123X045-1.json`), so one drive can hold every laptop's.
- Several profiles: it uses the one named after this computer (or its pending new name), else an older `site-profile.json`, else the only `<code>X<site>-<laptop>.json`. When that leaves more than one, it asks for **Load Profile...**, which picks a file anywhere.
- **New Profile** and **Edit Profile** open a form (`ui\ProfileEditor.ps1`) that writes the file, so nobody edits JSON by hand. The computer name is built from the study billing code, site number and laptop number (`<code>X<site>-<laptop>`, 1 unless it is a replacement). Time zones, sponsors and scripts are picked from lists, and **Scan USB** lists installer folders.
- **Go to Page** (or double-clicking a step) opens the page that does it.

Every field in the profile is optional:

```json
{
  "Site": "045",
  "ComputerName": "ABC123X045-1",
  "PhotographerPassword": "sunflower",
  "TimeZone": "Eastern Standard Time",
  "Sponsor": "Example Sponsor",
  "Installers": ["Example Study (v6.1.0) Part 1"],
  "Users": [{ "Prefix": "Dr.", "First": "Jane", "Last": "Doe" }],
  "Scripts": { "Reboot script": true, "BGInfo": true, "Windows Update script": false },
  "ResolveMdm": true
}
```

- `Site`: the site number, shown on the Setup page. The editor also uses it in the computer name.
- `ComputerName`: study PCs are `<billing code>X<site number>-<laptop number>` (`-1`, or `-2` for a replacement). A hand-written name may use `{Serial}`, which becomes the service tag's letters and digits, shortened from the left to fit in 15 characters. A rename waiting for a restart counts as done; the Restart step after it is done once Windows runs under the new name.
- `PhotographerPassword`: the `Site Photographer` password, in plain text. It is normalized as on the Computer page (letters only, lower case). Done when it matches the password the toolkit last set on this computer.
- `TimeZone`: a Windows time zone Id (`Get-TimeZone -ListAvailable`). The Sync time step is listed with it and has no status.
- `Sponsor`: a name from the sponsor list. LogMeIn is done when it is installed (for any sponsor).
- `Installers`: installer folder names. One is done when Capture recorded that folder as its install source.
- `Users`: site users; the username is made as on the Users page (`jdoe`). Done when the local account exists.
- `Scripts`: `true` for On, `false` for Off (Not installed counts as Off).
- `ResolveMdm`: enroll in Resolve MDM.

`DeployToolkit-ProfileEditor.exe` (`Profile-Editor.ps1`) is the same editor on its own, for making profiles on any Windows computer without the toolkit or administrator rights. **New** and **Open...** start a new profile or load one, **Save...** keeps the window open, **Dark theme** switches it the same way as the toolkit's box (the choice is shared), and closing with unsaved changes asks first. `-ProfilePath` opens a file at start.

Fields it can't use (unknown time zone or sponsor, an invalid name, unknown fields) are listed under the profile's name and in the log; the rest of the profile is still used.

Steps are listed in Run All order: computer name, Site Photographer password, time zone, sync time, restart, LogMeIn, Capture installers, site users, scripts, Resolve MDM.

**Run All** (after a confirmation) runs every step that isn't done, in the order listed, on one background task; **Run Step** runs the selected one. Each row shows RUNNING with a timer, then DONE or FAILED with the result, and every result is logged. The run stops at the first step that fails. Installs share the one-installer-at-a-time guard with the other pages. What each step does:

- Time zone: `Set-TimeZone`. Sync time: starts Windows Time if needed and runs `w32tm /resync /force`.
- Computer name: `Rename-Computer`; the Computer page and header show the pending name.
- Restart: restarts the computer at once. In a Run All, the toolkit reopens on the Setup page after sign-in and runs the steps after Restart by itself. It doesn't carry on if Windows still isn't using the new name.
- LogMeIn: downloads and installs it for the sponsor, as on Remote Access. Resolve MDM: installs `Provisioning.ppkg` and waits up to 3 minutes for enrollment.
- Capture: finds the named installer folder (holding `setup.exe`) on a USB drive or next to the toolkit and runs it with `-SilentArgs`. When it succeeds, the trainer login (`<computer name>\trainer`) is copied to the clipboard, as on the Capture page.
- Site user: created as on the Users page, with the temporary password `Example1`.
- Scripts: installs from the Scripts folder if needed, then turns the task on or off.

When the run finishes it says how far it got. If a step needs a restart (a rename run on its own, or an installer exit code 1641 or 3010), it offers to restart and reopens the toolkit on the Setup page.

As soon as the run's last Capture installer succeeds, and no restart is needed, a message offers to open Capture and fill in the trainer login (see **Sign In as Trainer** below) while the remaining steps, such as Resolve MDM, keep running. When Capture was the last step, or the run ended right after it, the finish message makes the offer instead.

### Computer Page

- Computer name: shows the current name, validates the new one (1-15 letters, digits or hyphens; no leading/trailing hyphen; not only digits), renames via `Rename-Computer` as soon as you click, then offers to restart.
- Site Photographer password: the entered password is normalized (symbols, spaces and numbers removed, letters lower-cased); the account is set to never expire and the user cannot change the password.
- Date, time and time zone: picking a time zone from the dropdown sets it right away (`Set-TimeZone`). **Sync Time** starts the Windows Time service if needed and syncs the clock with the time server (`w32tm /resync /force`).
- Windows Update: **Check for Updates** searches for updates in the background using the Windows Update Agent API and shows the result (up to date, updates available, or the error) with the update titles in a list below. When updates are found, **Install** downloads and installs them in the background, then lists each update as installed, failed or skipped and offers to restart if needed. Updates that need user input (their own prompts) are skipped.
- Restart: before either restart, the toolkit registers a one-shot scheduled task (`DeployToolkit Reopen`, run at the next sign-in of the same Windows user with highest privileges) that opens it again on the same page with `-StartPage`. Every start removes the task, so it runs only once. A Run/RunOnce key can't be used because Windows doesn't start elevated programs from it.

### Remote Access Page

- LogMeIn: shows whether LogMeIn is installed, loads the sponsor list from CSV, downloads the latest `logmein.msi` via `curl.exe` and installs it silently with the selected `DEPLOYID` using `msiexec.exe`. Asks first if LogMeIn is already installed.
- Resolve MDM: shows the enrollment status and enrolls with `Provisioning.ppkg` (`Install-ProvisioningPackage`).
- BitLocker Encryption Status: shows whether the system drive is encrypted (green), encrypting or decrypting with the percentage done (amber, refreshed every 10 seconds while the page is open), encrypted with protection off or no recovery key (amber), or not encrypted (red).

### Capture Page

- Scans attached USB drives for folders containing `setup.exe`. The scan runs automatically the first time the page is opened, can be cancelled, and can be repeated with **Scan USB**.
- **Browse...** picks a `setup.exe` from anywhere (another folder, network share or drive) when none is on the USB drive, and adds its folder to the list. A new USB scan clears browsed entries.
- Lists each installer as `<sponsor>-<billing code> (<Capture version>)`, read from its folder name: `Acme AX-101 (-1234) (2026-08-13) (v6.1.0) Part 1` shows as `Acme-1234 (v6.1.0)`. The sponsor is every word before the first one with a digit (the protocol number), and the billing code is the 4 digits after a dash in parentheses. The folder name is shown dimmed to the right (its full path when the same folder name is listed twice). A folder name without those parts shows in full, with its path dimmed.
- Lets you choose the installer folder; it runs silently with `/S /v/qn`.
- Response code generator (replaces `ResponseCodeGenerator.exe`): type the 8-character request code into **Request code** and the **Response code** box fills in (this public copy uses a placeholder calculation). While the toolkit is open, it also answers Capture's requests on the `CapturePipe` named pipe and fills in the request code automatically; the label beside the boxes shows whether auto-fill is ready.
- Installers that are already installed show in green with the word "Installed" (a legend under the list explains the colors). An installer is matched by its folder name against the folder each installed Capture was installed from (the `InstallSource` recorded in Programs and Features), so study builds of the same version are told apart. For an installed version with no recorded source, it falls back to matching the version: from the installer's folder name or path (for example `v3.6.0`), else from `setup.exe`'s product version, against `C:\Program Files (x86)\Example Imaging Inc\Capture v*`.
- Asks first if a version of Capture is already installed.
- **Sign In as Trainer** opens Capture (the version just installed, else the newest; an open one is reused) and, with UI Automation, presses its **setup** button (`btnSetup`), types the trainer login into the username box (`txtUser`) and puts the cursor in the password box (`pwdPassword`). It never fills in the password. It waits up to 90 seconds in the background; if the sign-in page doesn't appear, it says so and the login stays on the clipboard for Ctrl+V. Capture is started from the toolkit, so it runs as administrator, as it does from the Cleanup Tool.
- Runs the installer in the background, so the rest of the toolkit stays usable. The text beside **Browse...** shows a running timer, then the result; a message reports success, reboot-required codes or the exit code. After a successful install, the trainer login for Capture's first sign-in (`<computer name>\trainer`, using the computer's current name) is copied to the clipboard and the message says so. **Copy Trainer Login**, under the response code, copies it again in case that copy failed or was overwritten. When no restart is needed, the success message also offers to open Capture and fill in the login. **Scan USB**, **Browse...** and **Install Selected** wait until it finishes, as do the Cleanup Tool's **Clean** and **Set Site IDs**. Another install (LogMeIn, Resolve MDM, Scripts, Windows Update) can't start until it is done, and closing the toolkit asks first.

### Users Page

- Create site user: first name, last name and optional prefix. The username fills in as first initial + last name (letters only, lower case) and can be edited. The temporary password defaults to `Example1`. The user is added to the local `SSCT` group (created if missing) and must change the password at first sign-in.
- If every installed protocol uses SSO, the page warns that local users are usually not needed and asks before creating one.
- Lists the local users in the `SSCT` group. Reset Password sets a new temporary password (expired, so it must be changed at next sign-in); Change Name sets the full name.
- Delete User removes the selected Windows account after a Yes/No that names it. This is the only place the toolkit deletes a user. `Site Photographer`, `SharedAdmin`, `Administrator` and the signed-in account cannot be deleted.
- Create SharedAdmin Account asks for a password, then creates `SharedAdmin` (password never expires, user cannot change it) in the local Administrators group.
- Site user and `SharedAdmin` passwords are never stored on disk. The `Site Photographer` password is stored encrypted in `C:\ProgramData\DeploymentToolkit\Private\photographer.dat`, and in plain text in any site profile that sets it.

### Cleanup Tool Page

Ported from the Cleanup Tool in the older Setup Tool (`SetupTool.ps1`, not included in this repo), like the Users, Remote Access and Summary features.

- Lists `C:\ProgramData\ExampleImaging\Capture v*` versions, split into "needs cleanup" (a one-character site/PID folder exists under `Databases\*\`) and "already clean". Dirty versions are preselected.
- After confirmation, for each selected version: deletes `SSCT_System_Data*.sdf`, `Temp`, and everything in `Databases` except `Registered_Users.sdf` (kept at any depth; registered users are never deleted by cleanup); clears `C:\Calibration Report`; removes 3D scanner calibration data for v3.4.0-v3.5.1; prefixes that version's `DiagLib` logs with `CU-`.
- Opens each cleaned version's Capture (`C:\Program Files (x86)\Example Imaging Inc\<version>\Capture.exe`) with the trainer login filled in, as **Sign In as Trainer** does, so the Site ID can be set, and waits for it to close. If the login can't be filled in, the waiting message says to paste it with Ctrl+V. If that EXE is missing, it warns you to set the Site ID manually.
- Finally sets every local `SSCT` group member to change password at next logon. If that step fails, it reports that the databases were cleaned but the passwords were not expired.
- **Set Site IDs** opens every installed version in turn, also with the trainer login filled in, so its Site ID can be set. First it copies `Registered_Users.sdf` from the first version that has one to versions that have none; an existing `Registered_Users.sdf` is never overwritten.

### Summary Page

- Shows computer name, service tag, model, date and time, time zone, Wi-Fi, BitLocker, LogMeIn, Resolve MDM, installed Capture versions and the number of site users, with an OK, CHECK or ACTION tag on each status. No site users is CHECK, unless every installed protocol uses SSO: then the row reads "N/A - SSO only" and is OK. Refreshes each time the page is opened, at launch, and when you leave another page (at most every 10 seconds).
- Double-clicking a check, or selecting it and pressing Enter, opens the page that fixes it (Computer name, Date and time and Time zone: Computer; BitLocker, LogMeIn and Resolve MDM: Remote Access; Capture; Site users: Users). Service tag, Model and Wi-Fi have no page. A protocol opens the Cleanup Tool for Set Site IDs.
- The same checks put a dot next to Remote Access, Capture, Users and Cleanup Tool in the sidebar, colored by the page's worst check (a protocol with no Site ID, or a version that needs cleanup, makes the Cleanup Tool amber). Hovering over the page says what the color means.
- Lists installed protocols with their version, SSO use, and the Site ID last logged by Capture (`C:\ProgramData\ExampleImaging\DiagLib`). A cleaned version shows "Not set" until its Site ID is set again.
- **No User Sheet** (technician initials required) is for a computer that ships without a user sheet, so its site photographer password, time zone or users may not be set. It puts `No user sheet provided. AB 29DEC2026` (initials and today's date) at the top of the comments, keeping what is there. Clicking it again updates the note.
- **Save Report** (technician initials required) saves a JPG picture of the window plus a `.txt` with the same name, containing every check, the protocols, initials and comments, and a copy of the toolkit log (`.log`, see [Log File](#log-file)).
- **Open Log Folder** opens the toolkit's log folder (see [Log File](#log-file)).

### Theme

The **Dark theme** check box at the bottom of the sidebar switches the window between light and dark. The choice is saved to `C:\ProgramData\DeploymentToolkit\settings.json` and restored on the next launch. Message boxes and file dialogs keep the Windows look.

### Pre-flight Check

At launch, a background check looks for what a setup would be missing: a pending restart, an internet connection, at least 20 GB free on the system drive, the sponsor list, the Scripts folder and `Provisioning.ppkg`, and a USB drive (only when Capture isn't installed yet). The header shows the result as a badge left of the version: **PRE-FLIGHT OK** in green, or **N PRE-FLIGHT ISSUES** in amber with the list in its tooltip. Clicking the badge lists each issue (clicking one opens the page that fixes it) and offers **Check again**. The result is written to the log.

### Update Check

When the EXE starts (not `dev` builds or script runs), it reads the latest version from a public gist that the release workflow updates, in the background with a 5-second timeout, so the window never waits for it. The repository is private, so it can't ask GitHub's releases API directly. If that version is newer than the running one, the header shows a link next to the version (for example **Update available: v3.0.2**) that opens the download page. The result, or why the check failed (for example no network), is written to the log. A 404, 401 or 403 is logged as "Update check unavailable" rather than an error.

### Log File

Every run appends to one rolling log per computer: `C:\ProgramData\DeploymentToolkit\Logs\DeployToolkit.log`. Each line is timestamped and shows a level (`INFO`, `WARN`, `ERROR`). The log records when the toolkit starts (version, computer name, Windows user) and closes, every message the toolkit shows, every external program it runs (command line, exit code and duration), and changes that show no message (time zone, user full name, scripts turned on or off, auto-filled response codes). Passwords are written as `****`. When the log passes 5 MB it is renamed to `DeployToolkit.1.log` (replacing the previous one) and a new `DeployToolkit.log` starts. The folder is outside `C:\ProgramData\ExampleImaging`, so the Cleanup Tool never deletes it.

### Scripts Page

- For the Reboot script (`RebootShutdown` task), BGInfo (`BginfoDesktop`) and the Windows Update script (`WindowsUpdate`), shows On/Off/Not installed and offers Install, Turn On and Turn Off.
- Installers come from the Scripts folder (see [Scripts Folder](#scripts-folder)).

## Troubleshooting

- No sponsors shown:
  - Check `sponsors.csv` exists and has `Sponsor,DeployID` headers.
- Build fails on module install:
  - Check the internet connection and that the PowerShell Gallery is reachable.
- Build fails mentioning the icon:
  - Confirm `assets\toolkit.ico` exists next to `Build-Toolkit-Exe.ps1`.
- Build fails with "is not a valid version":
  - Pass `-Version` (or tag) as `vMAJOR.MINOR[.BUILD[.REVISION]]`, for example `v1.2.0`. Suffixes like `-beta` are not supported.
- EXE missing after workflow run:
  - Check workflow logs and confirm `build/DeployToolkit.exe` was produced.
- Capture install returns non-zero exit code:
  - Run that installer's `setup.exe` from its folder manually.

## License

Released under the MIT License. See [LICENSE](LICENSE).
