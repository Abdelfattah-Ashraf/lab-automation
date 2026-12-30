$ErrorActionPreference = 'Stop'
$s = @()
function Log($m) { Write-Host $m; $script:s += $m }
Log ("host: " + (Get-CimInstance Win32_OperatingSystem).Caption)

# ---------- folders ----------
$iso = 'C:\lab\iso'; $vms = 'C:\lab\vms'
New-Item -ItemType Directory -Force -Path $iso, $vms | Out-Null

# ---------- 1. download the Windows Server 2022 evaluation ISO ----------
$srvIso = Join-Path $iso 'server2022.iso'
if (-not (Test-Path $srvIso)) {
    Log 'downloading Windows Server 2022 eval ISO'
    curl.exe -sSL -o $srvIso 'https://go.microsoft.com/fwlink/?linkid=2195280'
}
Log ("iso bytes: " + (Get-Item $srvIso).Length)

# ---------- 2. answer file on a small VHDX ----------
$ansVhd = Join-Path $vms 'answer.vhdx'
if (Test-Path $ansVhd) { Remove-Item $ansVhd -Force }
New-VHD -Path $ansVhd -SizeBytes 64MB -Fixed | Out-Null
$disk = Mount-VHD -Path $ansVhd -Passthru | Get-Disk
Initialize-Disk -Number $disk.Number -PartitionStyle MBR -ErrorAction SilentlyContinue | Out-Null
$part = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
Format-Volume -Partition $part -FileSystem FAT32 -NewFileSystemLabel ANSWERS -Confirm:$false | Out-Null
$dl = (Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter).DriveLetter + ':'
Log "answer drive $dl"

$adminPwd = 'P@ssw0rd2026!'
$xml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
<settings pass="windowsPE">
<component name="Microsoft-Windows-International-Core-WinPE" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
<SetupUILanguage><UILanguage>en-US</UILanguage></SetupUILanguage>
<InputLocale>en-US</InputLocale><SystemLocale>en-US</SystemLocale><UILanguage>en-US</UILanguage><UserLocale>en-US</UserLocale>
</component>
<component name="Microsoft-Windows-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
<DiskConfiguration>
<Disk wcm:action="add">
<DiskID>0</DiskID><WillWipeDisk>true</WillWipeDisk>
<CreatePartitions>
<CreatePartition wcm:action="add"><Order>1</Order><Type>EFI</Type><Size>300</Size></CreatePartition>
<CreatePartition wcm:action="add"><Order>2</Order><Type>MSR</Type><Size>16</Size></CreatePartition>
<CreatePartition wcm:action="add"><Order>3</Order><Type>Primary</Type><Extend>true</Extend></CreatePartition>
</CreatePartitions>
<ModifyPartitions>
<ModifyPartition wcm:action="add"><Order>1</Order><PartitionID>1</PartitionID><Format>FAT32</Format><Label>System</Label></ModifyPartition>
<ModifyPartition wcm:action="add"><Order>2</Order><PartitionID>2</PartitionID></ModifyPartition>
<ModifyPartition wcm:action="add"><Order>3</Order><PartitionID>3</PartitionID><Format>NTFS</Format><Label>Windows</Label><Letter>C</Letter></ModifyPartition>
</ModifyPartitions>
</Disk>
</DiskConfiguration>
<ImageInstall><OSImage>
<InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/INDEX</Key><Value>2</Value></MetaData></InstallFrom>
<InstallTo><DiskID>0</DiskID><PartitionID>3</PartitionID></InstallTo>
</OSImage></ImageInstall>
<UserData><AcceptEula>true</AcceptEula><FullName>Lab</FullName><Organization>Lab</Organization></UserData>
</component>
</settings>
<settings pass="specialize">
<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
<ComputerName>DC</ComputerName>
<TimeZone>Arab Standard Time</TimeZone>
</component>
</settings>
<settings pass="oobeSystem">
<component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
<OOBE><HideEULAPage>true</HideEULAPage><SkipMachineOOBE>true</SkipMachineOOBE><SkipUserOOBE>true</SkipUserOOBE><HideLocalAccountScreen>true</HideLocalAccountScreen><HideOEMRegistrationScreen>true</HideOEMRegistrationScreen><HideOnlineAccountScreens>true</HideOnlineAccountScreens><HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE><ProtectYourPC>3</ProtectYourPC></OOBE>
<UserAccounts><AdministratorPassword><Value>$adminPwd</Value><PlainText>true</PlainText></AdministratorPassword></UserAccounts>
<AutoLogon><Password><Value>$adminPwd</Value><PlainText>true</PlainText></Password><Enabled>true</Enabled><LogonCount>999</LogonCount><Username>Administrator</Username></AutoLogon>
<FirstLogonCommands>
<SynchronousCommand wcm:action="add"><Order>1</Order><CommandLine>cmd /c powercfg /h off</CommandLine></SynchronousCommand>
<SynchronousCommand wcm:action="add"><Order>2</Order><CommandLine>cmd /c reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v EnableLUA /t REG_DWORD /d 0 /f</CommandLine></SynchronousCommand>
</FirstLogonCommands>
</component>
</settings>
</unattend>
"@
# Windows Setup only reads the answer file when it carries a UTF-8 BOM (or UTF-16);
# Set-Content in PowerShell 7 writes UTF-8 without a BOM, so write the bytes explicitly.
$utf8Bom = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText("$dl\autounattend.xml", $xml, $utf8Bom)
Log ("answer file bytes: " + (Get-Item "$dl\autounattend.xml").Length)
Dismount-VHD -Path $ansVhd

# ---------- 2b. management tools (vmconnect) ----------
if (-not (Test-Path 'C:\Program Files\Hyper-V\vmconnect.exe')) {
    try { Install-WindowsFeature -Name Hyper-V-Tools -ErrorAction SilentlyContinue | Out-Null } catch { }
}

# ---------- 3. network + VM ----------
if (-not (Get-VMSwitch -Name LabNet -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name LabNet -SwitchType Internal | Out-Null
}
if (Get-VM -Name DC -ErrorAction SilentlyContinue) { Stop-VM DC -TurnOff -Force; Remove-VM DC -Force }
$vmDir = Join-Path $vms 'DC'
New-Item -ItemType Directory -Force -Path $vmDir | Out-Null
New-VM -Name DC -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath (Join-Path $vmDir 'DC.vhdx') -NewVHDSizeBytes 60GB | Out-Null
Set-VMProcessor -VMName DC -Count 2
Set-VMMemory -VMName DC -DynamicMemoryEnabled $false
New-VHD -Path (Join-Path $vmDir 'data.vhdx') -SizeBytes 40GB -Dynamic | Out-Null
          Add-VMHardDiskDrive -VMName DC -Path (Join-Path $vmDir 'data.vhdx')
          Add-VMDvdDrive -VMName DC -Path $srvIso
Add-VMHardDiskDrive -VMName DC -Path $ansVhd
$dvd = Get-VMDvdDrive -VMName DC
Set-VMFirmware -VMName DC -FirstBootDevice $dvd
Set-VMFirmware -VMName DC -EnableSecureBoot Off
Start-VM -Name DC
Log 'DC started, waiting for the guest to answer PowerShell Direct'

# ---------- 4. wait for the guest ----------
$cred = New-Object System.Management.Automation.PSCredential('Administrator', (ConvertTo-SecureString $adminPwd -AsPlainText -Force))
$ok = $false
$diagShot = $false
$start = Get-Date
$deadline = (Get-Date).AddMinutes(45)
while ((Get-Date) -lt $deadline) {
    try { $hb = (Get-VMIntegrationService -VMName DC -Name Heartbeat).PrimaryStatusDescription } catch { $hb = 'n/a' }
    $cpu = try { [math]::Round((Get-VM DC).CPUUsage, 0) } catch { -1 }
    $vhdx = try { [math]::Round((Get-Item (Join-Path $vmDir 'DC.vhdx')).Length / 1GB, 2) } catch { -1 }
    Write-Host "$((Get-Date).ToString('HH:mm:ss')) vm=$((Get-VM DC).State) heartbeat=$hb cpu=${cpu}% vhdx=${vhdx}GB"
    if (-not $diagShot -and $vhdx -ge 0 -and ((Get-Date) -gt $start.AddMinutes(4))) {
        $diagShot = $true
        try {
            New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null
            $vc = Start-Process 'C:\Program Files\Hyper-V\vmconnect.exe' -ArgumentList 'localhost','DC' -PassThru -ErrorAction Stop
            Start-Sleep 10
            Save-WindowShotTitle -TitleLike 'DC' -Path 'C:\lab\shots\diag_console.png' -TimeoutSec 20
            Stop-Process -Id $vc.Id -Force -ErrorAction SilentlyContinue
        } catch { Write-Host "console shot: $($_.Exception.Message)" }
    }
    try {
        $sess = New-PSSession -VMName DC -Credential $cred -ErrorAction Stop
        $ok = $true
        Log "guest reachable at $((Get-Date).ToString('HH:mm:ss'))"
        break
    } catch { Start-Sleep 20 }
}
if (-not $ok) {
    $v = Get-VM DC
    Log "FAILED: vm state=$($v.State) uptime=$($v.Uptime)"
    throw 'guest never became reachable'
}
Invoke-Command -Session $sess -ScriptBlock {
              $d = Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' } | Select-Object -First 1
              if ($d) {
                  Initialize-Disk -Number $d.Number -PartitionStyle GPT
                  $pt = New-Partition -DiskNumber $d.Number -UseMaximumSize -AssignDriveLetter
                  Format-Volume -Partition $pt -FileSystem NTFS -NewFileSystemLabel 'BackupDisk' -Confirm:$false | Out-Null
                  Set-Partition -DriveLetter $pt.DriveLetter -NewDriveLetter E
              }
              'volumes: ' + ((Get-Volume | ForEach-Object { "$($_.DriveLetter):$($_.FileSystemLabel)" }) -join ',')
          }
          $info = Invoke-Command -Session $sess -ScriptBlock {
    [pscustomobject]@{
        Name = $env:COMPUTERNAME
        OS   = (Get-CimInstance Win32_OperatingSystem).Caption
        Build = (Get-CimInstance Win32_OperatingSystem).BuildNumber
        Session = (Get-Process -Name explorer -ErrorAction SilentlyContinue | Select-Object -First 1).SessionId
    }
}
Log ("guest: " + ($info | Out-String))

# ---------- 5. screenshot from inside the guest ----------
$shotPs = @'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$b = New-Object System.Drawing.Bitmap 1024,768
$g = [System.Drawing.Graphics]::FromImage($b)
$g.CopyFromScreen(0,0,0,0,$b.Size)
New-Item -ItemType Directory -Force -Path C:\shots | Out-Null
$b.Save('C:\shots\test.png')
"ok $((Get-Item C:\shots\test.png).Length)"
'@
Invoke-Command -Session $sess -ScriptBlock { param($p) Set-Content -Path C:\shot.ps1 -Value $p } -ArgumentList $shotPs
Invoke-Command -Session $sess -ScriptBlock {
    schtasks /create /tn shot /tr "powershell -ExecutionPolicy Bypass -File C:\shot.ps1" /sc once /st 23:59 /ru Administrator /rp 'P@ssw0rd2026!' /it /f | Out-Null
    schtasks /run /tn shot | Out-Null
    Start-Sleep 12
    if (Test-Path C:\shots\test.png) { 'shot bytes: ' + (Get-Item C:\shots\test.png).Length } else { 'shot missing' }
}
Copy-Item -FromSession $sess -Path C:\shots\test.png -Destination 'C:\lab\test.png' -ErrorAction SilentlyContinue
if (Test-Path 'C:\lab\test.png') {
    Log ("captured png bytes: " + (Get-Item 'C:\lab\test.png').Length)
    Copy-Item 'C:\lab\test.png' "$env:GITHUB_WORKSPACE\guest-desktop.png"
}
$s -join "`n" | Out-File -Encoding utf8 -Append $env:GITHUB_STEP_SUMMARY

