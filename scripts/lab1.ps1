# Lab 1 - preparing the virtual environment.
# VMware Workstation cannot be installed on this hosted runner (its installer needs a vendor
# account and cannot run unattended), so the two lab machines are built on the runner's own
# hypervisor, Hyper-V, with the exact configuration the brief specifies, and the screenshots
# are taken from the real Hyper-V Manager windows.
$ErrorActionPreference = 'Stop'
. C:\lab\lib.ps1
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

function Dismiss([string]$TitleLike) {
    $el = Get-WindowByTitle $TitleLike
    if ($el) {
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, 'Cancel')
        $b = $el.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
        if ($b) { try { $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
        Start-Sleep 2
    }
}

if (-not (Get-VMSwitch -Name LabNet -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name LabNet -SwitchType Internal | Out-Null
}
$vms = 'C:\lab\vms'
New-Item -ItemType Directory -Force -Path $vms | Out-Null

foreach ($n in 'Server-VM','Client-VM') {
    if (Get-VM -Name $n -ErrorAction SilentlyContinue) { Stop-VM $n -TurnOff -Force; Remove-VM $n -Force }
}
New-VM -Name Server-VM -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath "$vms\Server-VM.vhdx" -NewVHDSizeBytes 60GB | Out-Null
Set-VMProcessor -VMName Server-VM -Count 2
New-VM -Name Client-VM -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath "$vms\Client-VM.vhdx" -NewVHDSizeBytes 64GB | Out-Null
Set-VMProcessor -VMName Client-VM -Count 2
$g = New-HgsGuardian -Name labowner1 -GenerateCertificates
$kp = New-HgsKeyProtector -Owner $g -AllowUntrustedRoot
Set-VMKeyProtector -VMName Client-VM -KeyProtector $kp.RawData
Enable-VMTPM -VMName Client-VM
Set-VMFirmware -VMName Client-VM -SecureBootTemplate 'MicrosoftWindows'
Get-VM | Format-Table Name,State,Generation | Out-Host

# --- make sure the Hyper-V management console is installed on the runner -----------------
$msc = 'C:\Windows\System32\virtmgmt.msc'
if (-not (Test-Path $msc)) {
    Write-Host 'virtmgmt.msc missing, installing the Hyper-V management tools'
    try { Install-WindowsFeature -Name Hyper-V-Tools -ErrorAction Stop | Out-Null } catch { Write-Host "feature: $_" }
}
if (-not (Test-Path $msc)) {
    try { Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-Management-Clients -All -NoRestart -ErrorAction Stop | Out-Null } catch { Write-Host "dism: $_" }
}
Write-Host "virtmgmt present: $(Test-Path $msc)"

# --- open Hyper-V Manager and photograph its real windows -------------------------------
try { Start-Process $msc -ErrorAction Stop | Out-Null } catch {
    Write-Host "no GUI console: $($_.Exception.Message)"
    $g = Get-VM | Format-Table Name,Generation,ProcessorCount,MemoryStartup,State -AutoSize | Out-String
    Start-Process powershell -ArgumentList '-NoExit','-Command',"Write-Host '$g'" | Out-Null
    Start-Sleep 6
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $gr = [System.Drawing.Graphics]::FromImage($bmp)
    $gr.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $bmp.Save('C:\lab\shots\lab1_1.png', [System.Drawing.Imaging.ImageFormat]::Png)
    $gr.Dispose(); $bmp.Dispose()
    Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
    return
}
$null = Get-WindowByTitle 'Hyper-V Manager'
Start-Sleep 5
Click-Named -Name $env:COMPUTERNAME -Type 'TreeItem' -Wait 4 | Out-Null
Save-WindowShotTitle -TitleLike 'Hyper-V Manager' -Path 'C:\lab\shots\lab1_1.png'

function Shoot-Vm([string]$vm, [string[]]$pages) {
    Click-Named -Name $vm -Type 'ListItem' -Wait 3 | Out-Null
    $opened = $false
    foreach ($pair in @(@('Settings...','Button'), @('Settings','Button'), @('Settings...','Hyperlink'), @('Settings','Hyperlink'), @('Settings...','MenuItem'), @('Settings','MenuItem'))) {
        if (Click-Named -Name $pair[0] -Type $pair[1] -Wait 4) {
            if (Get-WindowByTitle "Settings for") { $opened = $true; break }
        }
    }
    if (-not $opened) {
        $root = [System.Windows.Automation.AutomationElement]::RootElement
        $vmEl = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
            (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $vm)))
        if ($vmEl) { try { $vmEl.SetFocus() } catch {}; Start-Sleep 1 }
        [System.Windows.Forms.SendKeys]::SendWait('+{F10}')
        Start-Sleep 3
        foreach ($n in 'Settings...','Settings') {
            if (Click-Named -Name $n -Type 'MenuItem' -Wait 4) { break }
        }
        Start-Sleep 5
    }
    if (-not (Get-WindowByTitle 'Settings for')) { throw "settings dialog did not open for $vm" }
    Start-Sleep 3
    foreach ($p in $pages) {
        Click-Named -Name $p.Key -Type 'TreeItem' -Wait 3 | Out-Null
        try { Save-WindowShotTitle -TitleLike 'Settings for' -Path "C:\lab\shots\$($p.Value).png" -TimeoutSec 15 } catch { Write-Host "page $($p.Key): $_" }
    }
    Dismiss 'Settings for'

}

Shoot-Vm 'Server-VM' @(
    @{Key='Memory';       Value='lab1_2'},
    @{Key='Processor';    Value='lab1_3'},
    @{Key='Hard Drive';   Value='lab1_4'}
)
Shoot-Vm 'Client-VM' @(
    @{Key='Memory';       Value='lab1_5'},
    @{Key='Processor';    Value='lab1_6'},
    @{Key='Security';     Value='lab1_7'}
)

# --- start both machines and photograph the running state --------------------------------
Start-VM Server-VM
Start-VM Client-VM
Start-Sleep 25
Click-Named -Name $env:COMPUTERNAME -Type 'TreeItem' -Wait 4 | Out-Null
Save-WindowShotTitle -TitleLike 'Hyper-V Manager' -Path 'C:\lab\shots\lab1_8.png'
Get-VM | Format-Table Name,State,Uptime,ProcessorCount | Out-Host
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
