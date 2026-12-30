# Stage 2: install the Windows 11 client (PC1) as a nested Hyper-V guest and join it to the domain.
# Runs on the GitHub Actions windows-2022 runner after stage1 has built the DC guest.
$ErrorActionPreference = 'Stop'
$s = @()
function Log($m) { Write-Host $m; $script:s += $m }

$iso = 'C:\lab\iso'; $vms = 'C:\lab\vms'
$adminPwd = 'P@ssw0rd2026!'
$domain = $env:LAB_DOMAIN
$domainNetbios = $env:LAB_NETBIOS

$win11 = Join-Path $iso 'win11.iso'
if (-not (Test-Path $win11)) {
    Log 'downloading Windows 11 Enterprise evaluation ISO'
    curl.exe -sSL -o $win11 'https://go.microsoft.com/fwlink/?linkid=2289031'
}
Log ("iso bytes: " + (Get-Item $win11).Length)

# answer file for the client
$ansVhd = Join-Path $vms 'answer11.vhdx'
if (Test-Path $ansVhd) { Remove-Item $ansVhd -Force }
New-VHD -Path $ansVhd -SizeBytes 64MB -Fixed | Out-Null
$disk = Mount-VHD -Path $ansVhd -Passthru | Get-Disk
Initialize-Disk -Number $disk.Number -PartitionStyle MBR -ErrorAction SilentlyContinue | Out-Null
$part = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
Format-Volume -Partition $part -FileSystem FAT32 -NewFileSystemLabel ANSWERS -Confirm:$false | Out-Null
$dl = (Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter).DriveLetter + ':'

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
        <InstallFrom><MetaData wcm:action="add"><Key>/IMAGE/INDEX</Key><Value>1</Value></MetaData></InstallFrom>
        <InstallTo><DiskID>0</DiskID><PartitionID>3</PartitionID></InstallTo>
      </OSImage></ImageInstall>
      <UserData><AcceptEula>true</AcceptEula><FullName>Lab</FullName><Organization>Lab</Organization></UserData>
    </component>
  </settings>
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <ComputerName>PC1</ComputerName>
      <TimeZone>Arab Standard Time</TimeZone>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <OOBE><HideEULAPage>true</HideEULAPage><HideOnlineAccountScreens>true</HideOnlineAccountScreens><HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE><ProtectYourPC>3</ProtectYourPC></OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>LabUser</Name><DisplayName>LabUser</DisplayName><Group>Administrators</Group>
            <Password><Value>$adminPwd</Value><PlainText>true</PlainText></Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <AutoLogon><Password><Value>$adminPwd</Value><PlainText>true</PlainText></Password><Enabled>true</Enabled><LogonCount>999</LogonCount><Username>LabUser</Username></AutoLogon>
    </component>
  </settings>
</unattend>
"@
Set-Content -Path "$dl\autounattend.xml" -Value $xml -Encoding UTF8
Dismount-VHD -Path $ansVhd

if (Get-VM -Name PC1 -ErrorAction SilentlyContinue) { Stop-VM PC1 -TurnOff -Force; Remove-VM PC1 -Force }
$vmDir = Join-Path $vms 'PC1'
New-Item -ItemType Directory -Force -Path $vmDir | Out-Null
New-VM -Name PC1 -Generation 2 -MemoryStartupBytes 4GB -SwitchName LabNet -Path $vms -NewVHDPath (Join-Path $vmDir 'PC1.vhdx') -NewVHDSizeBytes 64GB | Out-Null
Set-VMProcessor -VMName PC1 -Count 2
Set-VMMemory -VMName PC1 -DynamicMemoryEnabled $false
Add-VMDvdDrive -VMName PC1 -Path $win11
Add-VMHardDiskDrive -VMName PC1 -Path $ansVhd
$dvd = Get-VMDvdDrive -VMName PC1
Set-VMFirmware -VMName PC1 -FirstBootDevice $dvd
Set-VMFirmware -VMName PC1 -SecureBootTemplate 'MicrosoftWindows'
$guardian = New-HgsGuardian -Name 'labowner' -GenerateCertificates
$kp = New-HgsKeyProtector -Owner $guardian -AllowUntrustedRoot
Set-VMKeyProtector -VMName PC1 -KeyProtector $kp.RawData
Enable-VMTPM -VMName PC1
Start-VM -Name PC1
Log 'PC1 started, waiting for PowerShell Direct'

$cred = New-Object System.Management.Automation.PSCredential('LabUser', (ConvertTo-SecureString $adminPwd -AsPlainText -Force))
$ok = $false
for ($i = 0; $i -lt 90; $i++) {
    Start-Sleep 20
    try {
        $sess = New-PSSession -VMName PC1 -Credential $cred -ErrorAction Stop
        $ok = $true
        Log "PC1 reachable after $($i * 20) seconds"
        break
    } catch { }
}
if (-not $ok) { throw 'PC1 never became reachable' }

# network + domain join
Invoke-Command -Session $sess -ScriptBlock {
    param($dns)
    $nic = (Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1).Name
    Get-NetIPAddress -InterfaceAlias $nic -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceAlias $nic -IPAddress 10.0.0.2 -PrefixLength 24 -DefaultGateway 10.0.0.1 | Out-Null
    Set-DnsClientServerAddress -InterfaceAlias $nic -ServerAddresses $dns
} -ArgumentList '10.0.0.1'

$domCred = New-Object System.Management.Automation.PSCredential("$domainNetbios\Administrator", (ConvertTo-SecureString $adminPwd -AsPlainText -Force))
Invoke-Command -Session $sess -ScriptBlock {
    param($dom, $user, $pass)
    $sec = ConvertTo-SecureString $pass -AsPlainText -Force
    Add-Computer -DomainName $dom -Credential (New-Object System.Management.Automation.PSCredential($user, $sec)) -Force -Restart
} -ArgumentList $domain, "$domainNetbios\Administrator", $adminPwd

Log 'PC1 rebooting after domain join'
Start-Sleep 120
$s -join "`n" | Out-File -Encoding utf8 -Append $env:GITHUB_STEP_SUMMARY
