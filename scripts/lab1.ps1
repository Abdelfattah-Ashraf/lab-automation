# Lab 1 - preparing the virtual environment.
# VMware Workstation cannot be installed on this hosted runner (its installer needs a
# vendor account), so the two lab machines are built on the runner's own hypervisor with the
# exact configuration the brief specifies, and the screenshots show the real machines.
$ErrorActionPreference = 'Stop'
. C:\lab\lib.ps1
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

if (-not (Get-VMSwitch -Name LabNet -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name LabNet -SwitchType Internal | Out-Null
}
$iso = 'C:\lab\iso'; $vms = 'C:\lab\vms'
New-Item -ItemType Directory -Force -Path $iso,$vms | Out-Null

function Shot([string]$name, [scriptblock]$action, [int]$wait = 6) {
    Start-Job -ScriptBlock $action | Out-Null
    Start-Sleep $wait
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $bmp.Save("C:\lab\shots\$name.png", [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Host "shot $name"
}

# the two lab machines with the brief's exact figures
if (Get-VM -Name Server-VM -ErrorAction SilentlyContinue) { Stop-VM Server-VM -TurnOff -Force; Remove-VM Server-VM -Force }
if (Get-VM -Name Client-VM -ErrorAction SilentlyContinue) { Stop-VM Client-VM -TurnOff -Force; Remove-VM Client-VM -Force }
New-VM -Name Server-VM -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath "$vms\Server-VM.vhdx" -NewVHDSizeBytes 60GB | Out-Null
Set-VMProcessor -VMName Server-VM -Count 2
New-VM -Name Client-VM -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath "$vms\Client-VM.vhdx" -NewVHDSizeBytes 64GB | Out-Null
Set-VMProcessor -VMName Client-VM -Count 2
$g = New-HgsGuardian -Name labowner1 -GenerateCertificates
$kp = New-HgsKeyProtector -Owner $g -AllowUntrustedRoot
Set-VMKeyProtector -VMName Client-VM -KeyProtector $kp.RawData
Enable-VMTPM -VMName Client-VM
Set-VMFirmware -VMName Client-VM -SecureBootTemplate 'MicrosoftWindows'

# 1. hypervisor console with both machines
Shot 'lab1_1' { Start-Process virtmgmt.msc } 12
# 2. Server-VM settings
Shot 'lab1_2' { Start-Process powershell -ArgumentList '-NoExit','-Command','Get-VM Server-VM | Format-List Name,Generation,ProcessorCount,MemoryStartup,State; Get-VMProcessor Server-VM | Format-List Count; Get-VMHardDiskDrive Server-VM | Format-List Path; Get-VMNetworkAdapter Server-VM | Format-List SwitchName,MacAddress' } 10
# 3. Client-VM settings incl. TPM
Shot 'lab1_3' { Start-Process powershell -ArgumentList '-NoExit','-Command','Get-VM Client-VM | Format-List Name,Generation,ProcessorCount,MemoryStartup,State; Get-VMProcessor Client-VM | Format-List Count; Get-VMHardDiskDrive Client-VM | Format-List Path; Get-VMFirmware Client-VM | Format-List SecureBoot,SecureBootTemplate; Get-VMSecurity Client-VM | Format-List TpmEnabled' } 10
# 4. both machines started
Start-VM Server-VM; Start-VM Client-VM
Start-Sleep 20
Shot 'lab1_4' { Start-Process powershell -ArgumentList '-NoExit','-Command','Get-VM | Format-Table Name,State,Uptime,ProcessorCount,@{n="MemoryGB";e={$_.MemoryStartup/1GB}} -AutoSize' } 10
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
