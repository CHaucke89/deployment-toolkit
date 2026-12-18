# Files loaded by Profile-Editor.ps1 (the standalone site profile editor), in order (paths relative to src\).
# A subset of LoadOrder.ps1: no pages. Build-Toolkit-Exe.ps1 reads this list to inline them into DeployToolkit-ProfileEditor.exe.
@(
    'lib\Log.ps1'
    'lib\Validation.ps1'
    'lib\Sponsors.ps1'
    'lib\Usb.ps1'
    'lib\Status.ps1'
    'lib\SiteProfile.ps1'
    'ui\MainWindow.ps1'
    'ui\Progress.ps1'
    'ui\Theme.ps1'
    'ui\ProfileEditor.ps1'
)
