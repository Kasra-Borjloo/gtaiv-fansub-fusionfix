#Requires -Version 7.0
param([switch]$SmokeTest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$form = [Windows.Forms.Form]::new()
$form.Text = 'GTA IV FanSub + FusionFix'
$form.ClientSize = [Drawing.Size]::new(704, 388)
$form.StartPosition = 'CenterScreen'
$form.MinimumSize = $form.Size
$form.Font = [Drawing.Font]::new('Segoe UI', 10)
$form.AutoScaleMode = 'Dpi'

function Add-Control($Control, $X, $Y, $Width, $Height, $Text) {
    $Control.SetBounds($X, $Y, $Width, $Height)
    $Control.Text = $Text
    $form.Controls.Add($Control)
    return $Control
}

$null = Add-Control ([Windows.Forms.Label]::new()) 20 17 664 28 'FanSub + FusionFix compatibility patch'
$null = Add-Control ([Windows.Forms.Label]::new()) 20 50 664 48 'Requires a purchased copy of FanSub installed and activated with its official installer. The patch checks for the installed files. FanSub handles license verification.'
$path = Add-Control ([Windows.Forms.TextBox]::new()) 20 108 545 29 ''
$path.AccessibleName = 'Folder containing GTAIV.exe'
$browse = Add-Control ([Windows.Forms.Button]::new()) 575 106 108 31 'Browse folder'
$default = Join-Path ${env:ProgramFiles(x86)} 'Steam\steamapps\common\Grand Theft Auto IV\GTAIV'
if (Test-Path -LiteralPath (Join-Path $default 'GTAIV.exe')) { $path.Text = $default }

$activated = Add-Control ([Windows.Forms.CheckBox]::new()) 20 150 664 32 'I purchased FanSub and activated it with the official installer.'
$menus = Add-Control ([Windows.Forms.CheckBox]::new()) 20 185 664 29 'Use readable English text for the extra FusionFix menus.'
$menus.Checked = $true
$check = Add-Control ([Windows.Forms.Button]::new()) 20 229 125 36 'Check files'
$install = Add-Control ([Windows.Forms.Button]::new()) 155 229 125 36 'Install patch'
$restore = Add-Control ([Windows.Forms.Button]::new()) 290 229 125 36 'Restore files'
$install.Enabled = $false
$result = Add-Control ([Windows.Forms.TextBox]::new()) 20 280 663 87 'Select the folder containing GTAIV.exe.'
$result.Multiline = $true
$result.ReadOnly = $true
$result.ScrollBars = 'Vertical'
$result.AccessibleName = 'Installer status'

$browse.Add_Click({
    $picker = [Windows.Forms.FolderBrowserDialog]::new()
    try {
        if (Test-Path -LiteralPath $path.Text) { $picker.SelectedPath = $path.Text }
        if ($picker.ShowDialog($form) -eq 'OK') { $path.Text = $picker.SelectedPath }
    } finally { $picker.Dispose() }
})
$activated.Add_CheckedChanged({ $install.Enabled = $activated.Checked })

function Invoke-Patch([string]$Action) {
    if (!$path.Text.Trim()) { $result.Text = 'Select the folder containing GTAIV.exe.'; return }
    if ($Action -eq 'Restore' -and [Windows.Forms.MessageBox]::Show(
            $form, 'Restore the files backed up before installation?', 'Restore files', 'YesNo', 'Question') -ne 'Yes') { return }
    $form.UseWaitCursor = $true
    $result.Text = 'Working…'
    $result.Refresh()
    try {
        $arguments = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'Fix.ps1'), '-GamePath', $path.Text.Trim(), '-Action', $Action)
        if ($Action -eq 'Install') {
            $arguments += '-ActivatedFanSub'
            if ($menus.Checked) { $arguments += '-ReadableMenus' }
        }
        $start = [Diagnostics.ProcessStartInfo]::new()
        $start.FileName = (Join-Path $PSHOME 'pwsh.exe')
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
        $process = [Diagnostics.Process]::Start($start)
        try {
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
            $process.WaitForExit()
            $message = if ($process.ExitCode -eq 0) { $stdout.Result } else { $stderr.Result + $stdout.Result }
            $result.Text = [regex]::Replace($message, '\x1b\[[0-9;]*m', '').Trim()
        } finally { $process.Dispose() }
    } catch { $result.Text = $_.Exception.Message }
    finally { $form.UseWaitCursor = $false }
}

$check.Add_Click({ Invoke-Patch 'Check' })
$install.Add_Click({ if ($activated.Checked) { Invoke-Patch 'Install' } })
$restore.Add_Click({ Invoke-Patch 'Restore' })
try {
    if ($SmokeTest) {
        if ($install.Enabled) { throw 'Activation confirmation was not required.' }
        $activated.Checked = $true
        if (!$install.Enabled) { throw 'The confirmation did not enable installation.' }
        Write-Output 'Installer controls initialized.'
    } else { [void]$form.ShowDialog() }
} finally { $form.Dispose() }
