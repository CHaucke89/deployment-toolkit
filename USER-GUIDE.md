# Deployment Toolkit: User Guide

The Deployment Toolkit (`DeployToolkit.exe`) gathers the steps for setting up a
clinical study site computer into one window. Each page handles one part of
the job. This guide explains what each page is for and how to use it.

## Before You Start

Have these ready:

- A USB drive with the Capture installer folders (each with a `setup.exe`).
- (Optional) The sponsor list for LogMeIn: a `sponsors.csv` next to `DeployToolkit.exe` (only
  needed if the required sponsor is not listed in the embedded sponsor list).
- (Optional) The `Scripts` folder next to `DeployToolkit.exe` if not already present
  (should not be necessary on a newly imaged laptop; it will be found automatically).
- The laptop's site profile (for example `ABC123X045-1.json`), on the USB drive or next to `DeployToolkit.exe`, if
  you want the **Setup** page to do the work (see [Setup](#setup)).
- A network connection (LogMeIn is downloaded during install).

Double-click `DeployToolkit.exe` and click **Yes** if Windows asks for administrator
rights.

### The Window

- **Header**: the app name, this computer's name and, on the right, the
  toolkit version (for example `v1.0.0`, or `v1.0.0+5` for a build made 5
  changes after that release). When a newer release is out, **Update
  available** shows next to the version; click it to open the release page.
- **Pre-flight badge**: left of the version, the toolkit says whether
  anything is missing before you start (a pending restart, no internet, low
  disk space, no sponsor list, no `Scripts` folder, no USB drive).
  **PRE-FLIGHT OK** is green; **2 PRE-FLIGHT ISSUES** is amber. Hover over it to
  see the list, or click it to pick an issue and go to the page that fixes
  it. **Check again** in the same list runs the check again.
- **Sidebar**: pick a page on the left. **Dark theme** at the bottom
  switches to dark colors (as in the pictures below); the toolkit remembers
  the choice the next time it opens. A colored dot next to a page shows
  how its checks on the **Summary** page stand: green is done, amber is
  worth a look, red needs fixing. Hover over the page to see which. The dots update when the toolkit opens
  and as you move between pages.
- **Status bar**: shows what the toolkit is doing (or **Ready**) and where
  its log file is.

Pressing **Enter** in a text box clicks the button next to it (for example
**Rename Computer**). There is no Close button: close the toolkit with the
**X** in the title bar or press **Esc**. **Tab** moves between the buttons
and boxes, including the pages in the sidebar, and outlines the one you are on.

## Setup

The first page shows what this computer still needs, from the site's
profile, and can do it all for you.

![Setup page during Run All, installing Capture](images/01-setup.png)

- Put the laptop's profile (for example `ABC123X045-1.json`) next to
  `DeployToolkit.exe` or on the USB drive (in the drive's top folder). The toolkit
  finds it on its own when it is the only one there; with several, click
  **Load Profile...** and pick this laptop's.
- To make a profile, click **New Profile**; to change the one in use, click
  **Edit Profile**. Fill in the form: the computer name is built from the
  study billing code, site number and laptop number (for example
  `ABC123X045-1`; use 2 for a replacement laptop), **Photographer** is
  the Site Photographer password (letters only, stored in plain text in
  the profile), and time zone, sponsor and scripts are picked from lists.
  **Scan USB** lists the installers on the drive; tick the ones the site
  needs. For site users, type the first and last name (and an optional
  prefix) and click **Add User**; **Remove** takes the selected user off the
  list. Click **Save...** and save it to the USB drive's top folder. It is
  named after the computer (for example `ABC123X045-1.json`), so each
  laptop's profile can sit on the same drive.
- To make profiles without the toolkit, for example at your desk, use
  `DeployToolkit-ProfileEditor.exe`. It is the same form, needs no administrator
  rights, and has **New** and **Open...** buttons for working on several
  profiles, and its own **Dark theme** box. Closing it with unsaved changes
  asks first.

  ![Site Profile Editor](images/09-profile-editor.png)

- The site number and file show under **Site profile**. If parts of the file
  can't be used (for example a time zone or sponsor that doesn't exist), an
  amber line says so; hover over it for the list.
- **Steps** lists everything the profile asks for, in the order Run All does
  them: computer name, Photographer password, time zone, clock sync, a
  restart, LogMeIn, Capture installers, site users, scripts and
  Resolve MDM. Each one shows **DONE** or **TO DO**.
- Double-click a step, or select it and click **Go to Page**, to open the
  page where you do it. The list checks again each time you come back.
- **Run All** does every step marked **TO DO**, one after another, while
  you keep using the toolkit. **Run Step** does only the selected one. Each
  step shows **RUNNING**, then **DONE** or **FAILED** with the reason. If a
  step fails, the run stops there so you can fix it and run again; steps
  already done are skipped.
- After the rename, Run All restarts the computer. Sign in again with the
  same account: the toolkit opens on the Setup page and carries on with the
  rest by itself.
- As soon as Capture is installed, the toolkit offers to open it and
  fill in the trainer login. You can sign in while Run All finishes the rest,
  such as Resolve MDM.
- When an install needs a restart, the toolkit offers one at the end and opens
  again on the Setup page after you sign in.

## Computer

Basic computer settings.

![Computer page](images/02-computer.png)

- **Rename Computer**: type the new name (up to 15 letters, digits or
  hyphens) and click **Rename Computer**. Until you restart, **Current**
  shows the old and new name with a **RESTART PENDING** tag. The toolkit
  offers to restart, which is needed for the new name to take effect.
- **Site Photographer password**: the label shows the current password, or
  `<not set>` if the toolkit has not set one. Type the new password and click
  **Set Password**. Symbols, spaces and numbers are removed and letters are
  made lower case. The password never expires.
- **Time zone**: pick the site's time zone from the list. It applies right
  away, and the date and time show below it. Click **Sync Time** to set the
  clock from the internet time server.
- **Windows Update**: click **Check for Updates**. The check runs in the
  background and can take a few minutes, with a running timer. It then shows **Up to date** in
  green, or how many updates are available in amber, with their names
  listed below. Click **Install** to install them; this can take a while.
  When it finishes, the list shows which updates installed, failed or were
  skipped, and it asks to restart if Windows needs it.
- **Restart**: when you restart from the toolkit (after renaming or
  installing updates), it opens again on the same page after you sign back
  in.

## Remote Access

Sets up remote support.

![Remote Access page](images/03-remote-access.png)

- **LogMeIn**: choose the study sponsor and click **Install LogMeIn**. The
  toolkit downloads and installs LogMeIn into that sponsor's account. The
  status line shows whether LogMeIn is installed, and if it is, the toolkit
  asks before reinstalling.
- **Resolve MDM**: click **Enroll** to enroll the computer in device
  management. The status line shows whether it is already enrolled.
  Enrolling needs `Provisioning.ppkg` in the `Scripts` folder.
- **BitLocker encryption status**: shows whether the system drive is
  encrypted. Green means encrypted. Amber means encrypting or decrypting
  (with the percentage, which updates every 10 seconds), protection off, or
  no recovery key. Red means not encrypted. Click **Refresh** to check
  again.

## Capture

Installs Capture and works out the response codes for registering
users.

![Capture page after a scan, with response code filled in](images/04-capture.png)

1. Insert the USB drive. The toolkit scans it the first time you open the
   page. Click **Scan USB** to scan again. If the installer is somewhere
   else (another folder, a network share) or the scan finds nothing, click
   **Browse...** and pick its `setup.exe`.
2. Pick an installer from the list. Each one shows its sponsor, billing code
   and Capture version, such as `Acme-1234 (v6.1.0)`, with the folder
   name in gray beside it. Versions already installed on this computer show
   in **green** with the word "Installed"; the rest show in the normal text color.
   The legend under the list says the same.
3. Click **Install Selected**. The installer runs silently in the background
   with a running timer, so you can keep using the other pages. The toolkit
   reports when it is done or if a restart is needed.
4. When the install succeeds, the trainer login (`<computer name>\trainer`)
   is copied to the clipboard. Paste it with **Ctrl+V** when Capture asks you to sign in. Run All on the Setup page does the same.
   If the clipboard no longer holds it, click **Copy Trainer Login** at the
   bottom of the page to copy it again.
5. To skip the typing, answer **Yes** when the toolkit asks to open Capture, or click **Sign In as Trainer** at any time. The toolkit opens
   Capture, clicks **setup** and fills in the username. Type the password and
   click **next**.

**Request / Response Codes.** The toolkit calculates the response code from
the request code exactly as ResponseCodeGenerator.exe does, so RCG is
no longer required. Make sure the toolkit is open when registering users and
the request/response codes will populate automatically just like RCG.
In this public copy the calculation is a placeholder.
**Auto-fill ready** shows next to the **Response code** box when this is
working.

## Users

Manages the Windows accounts that site staff sign in with. This page won't be
used much as we move to SSO.

![Users page](images/05-users.png)

- **Create site user**: enter first and last name (and a prefix if
  needed). The username fills in automatically and can be edited. The
  temporary password is `Example1`; the user must choose a new one at first
  sign-in. New users are added to the `SSCT` group.
- If every installed protocol uses single sign-on (SSO), an amber note under
  **Create User** says so, since local users are usually not needed. The
  toolkit asks before creating one anyway.
- The list shows the users in the `SSCT` group. Select a user to **Reset Password**, **Change Name** or
  **Delete User**. Built-in accounts (Site Photographer, SharedAdmin,
  Administrator, and the signed-in account) cannot be deleted.
- **Create SharedAdmin Account** asks for a password and creates the shared
  administrator account. It is greyed out once the account exists.

## Cleanup Tool

Removes leftover Capture data to prep for shipment.

![Cleanup Tool page](images/06-cleanup.png)

- Versions that still have site data are listed under **Needs cleanup** and
  are already selected. Click **Clean Selected** and confirm.
- After cleaning, Capture opens for each cleaned version with the
  trainer login filled in. Type the password, set the Site ID, then close
  Capture to move on to the next one.
- Finally, all site users are set to change their password at next sign-in.
- **Set Site IDs** opens every installed version in turn the same way, so you
  can set the Site ID without cleaning.

Registered users are always kept.

## Summary

A final check of the whole setup, and the QC report.

![Summary page](images/07-summary.png)

1. Review the **Checks** list: computer name, service tag, model, date and
   time, time zone, Wi-Fi, BitLocker, LogMeIn, Resolve MDM, Capture versions and site users. Each status has a tag: **OK** (green),
   **CHECK** (amber, worth a look) or **ACTION** (red, needs fixing). Under
   **Protocols**, each installed protocol shows its version, Site ID and
   whether it uses SSO. The page checks again each time you open it; click
   **Refresh** to check again yourself. Double-click a check (or a
   protocol), or select it and press Enter, to go to the page that fixes it.
   Service tag, Model and Wi-Fi have no page.
2. Enter your initials and any comments. If you weren't given a user sheet
   for the site, click **No User Sheet**: it adds a note with your initials
   and today's date to the comments.
3. Click **Save Report** and pick where to save it. It saves a picture of
   the window (JPG), a text file with the same details and a copy of the
   toolkit log, all with the same name.

**Open Log Folder** opens the folder holding `DeployToolkit.log`, the toolkit's log of
everything it did on this computer. Send it along with the QC report if
something went wrong. Passwords are never written to the log.

## Scripts

Turns the helper scripts on or off.

![Scripts page](images/08-scripts.png)

For the Reboot script, BGInfo and the Windows Update script, the page shows
**On**, **Off** or **Not installed**. Use **Install**, **Turn On** or
**Turn Off** as needed. If the `Scripts` folder is missing, a red note says
so and **Install** is greyed out.

## Common Problems

| Problem | What to do |
|---|---|
| No sponsors in the LogMeIn list | Put `sponsors.csv` next to `DeployToolkit.exe` and restart the toolkit. |
| Resolve MDM says `Provisioning.ppkg` not found | Put the `Scripts` folder, with the `.ppkg` inside, next to `DeployToolkit.exe`. |
| Script or Resolve MDM buttons are greyed out | Put the `Scripts` folder next to `DeployToolkit.exe`. |
| "No installer found on the USB drive" | Check the drive has folders containing `setup.exe` and click **Scan USB**, or click **Browse...** and pick the `setup.exe`. |
| Capture install reports an error code | Run that installer's `setup.exe` from the USB drive by hand. |
| Request code does not fill in | Type the request code from Capture into the **Request code** box. |
| Summary shows a Site ID as "Not set" | Use **Set Site IDs** on the Cleanup Tool page. |
| Setup says no site profile was found | Put it in the USB drive's top folder or next to `DeployToolkit.exe` and click **Refresh**, or click **Load Profile...** and pick it. |
| A Setup step shows **FAILED** | Read the reason in the row, fix it (or do it on the step's page), click **Refresh**, then **Run All** again. |
| Setup did not carry on after the restart | Sign in with the same account that started Run All. If the toolkit says Windows is not using the new name yet, restart again, then click **Run All**. |
