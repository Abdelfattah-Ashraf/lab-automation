param([string]$Stage = '1')
$ErrorActionPreference = 'Continue'
$pw = 'Passw0rd2026'
function Log($m) { Add-Content -Path 'C:\guest-dc.log' -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
Log "stage $Stage start"

if ($Stage -eq '1') {
    if (Test-Path 'C:\stage1.done') { Log 'stage1 already done, exiting'; return }
    if (Test-Path 'C:\stage1.running') { Log 'stage1 already running, exiting'; return }
    Set-Content -Path 'C:\stage1.running' -Value 'x'
    New-Item -Path 'HKLM:\SOFTWARE\Microsoft\ServerManager' -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\ServerManager' -Name 'DoNotPopWACConsoleAtSMLaunch' -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\ServerManager' -Name 'DoNotOpenServerManagerAtLogon' -Value 1 -PropertyType DWord -Force | Out-Null
    Log 'server manager popups disabled'
    # auto logon so the guest comes back after the promotion reboot
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    Set-ItemProperty $k -Name AutoAdminLogon -Value '1'
    Set-ItemProperty $k -Name DefaultUserName -Value 'Administrator'
    Set-ItemProperty $k -Name DefaultPassword -Value $pw
    Set-ItemProperty $k -Name DefaultDomainName -Value 'TAHANI445307276'
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name labstage2 -Value ('powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 2')
    try {
        $nic = Get-NetAdapter -Physical | Select-Object -First 1
        Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled -ErrorAction SilentlyContinue
        Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress 10.0.0.1 -PrefixLength 24 -ErrorAction SilentlyContinue | Out-Null
        Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses 10.0.0.1 -ErrorAction SilentlyContinue
        Log 'static ip 10.0.0.1'
    } catch { Log ("ip: " + $_.Exception.Message) }
    try { Set-NetFirewallProfile -Profile Domain,Private,Public -Enabled False; Log 'firewall off' } catch { Log ("firewall: " + $_.Exception.Message) }
    try {
        powercfg -change -monitor-timeout-ac 0
        powercfg -change -standby-timeout-ac 0
        powercfg -change -hibernate-timeout-ac 0
        powercfg -change -disk-timeout-ac 0
        reg add 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' /v InactivityTimeoutSecs /t REG_DWORD /d 0 /f | Out-Null
        reg add 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization' /v NoLockScreen /t REG_DWORD /d 1 /f | Out-Null
        Log 'power and lock settings'
    } catch { Log ("power: " + $_.Exception.Message) }
    try {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 2'
        $trg = New-ScheduledTaskTrigger -AtStartup
        $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        Register-ScheduledTask -TaskName 'labstage2' -Action $act -Trigger $trg -Principal $prn -Force | Out-Null
        Log 'stage 2 startup task registered'
    } catch { Log ("task: " + $_.Exception.Message) }
    if ($env:COMPUTERNAME -ne 'DC') {
        try { Rename-Computer -NewName 'DC' -Force -ErrorAction Stop; Log 'renamed to DC, rebooting so the new name takes effect' } catch { Log ("rename: " + $_.Exception.Message) }
        Remove-Item 'C:\stage1.running' -Force -ErrorAction SilentlyContinue
        Start-Sleep 5
        Restart-Computer -Force
        return
    }
    Log 'computer name is already DC'
    $feat = Install-WindowsFeature -Name AD-Domain-Services,DNS,GPMC,RSAT-ADDS,RSAT-DHCP,DHCP -IncludeManagementTools
    Log ('features: success=' + $feat.Success + ' restart=' + $feat.RestartNeeded + ' exit=' + $feat.ExitCode)
    $modDir = "$env:SystemRoot\system32\WindowsPowerShell\v1.0\Modules"
    $psd1 = Get-ChildItem "$env:SystemRoot" -Filter 'ADDSDeployment.psd1' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    $hasCmd = [bool](Get-Command Install-ADDSForest -ErrorAction SilentlyContinue)
    $adMods = (Get-ChildItem $modDir -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'AD*' } | ForEach-Object { $_.Name }) -join ','
    $diag = @(
        'feature success=' + $feat.Success + ' restart=' + $feat.RestartNeeded + ' exit=' + $feat.ExitCode,
        'module dir exists=' + (Test-Path "$modDir\ADDSDeployment"),
        'AD modules: ' + $adMods,
        'ADDSDeployment.psd1: ' + $(if ($psd1) { $psd1.FullName } else { 'NOT FOUND' }),
        'Install-ADDSForest cmdlet: ' + $hasCmd
    )
    $diag | Set-Content -Path 'C:\diag.txt'
    foreach ($l in $diag) { Log ('diag: ' + $l) }
    if (-not $hasCmd -and $psd1) {
        try { Import-Module $psd1.FullName -Force -ErrorAction Stop; Log 'imported the module by path'; $hasCmd = [bool](Get-Command Install-ADDSForest -ErrorAction SilentlyContinue) } catch { Log ('import by path: ' + $_.Exception.Message) }
    }
    if (-not $hasCmd) {
        if (-not (Test-Path 'C:\stage1b.done')) {
            Set-Content -Path 'C:\stage1b.done' -Value 'rebooted once to register the AD DS modules'
            Log 'AD DS module missing, rebooting once to register it'
            Remove-Item 'C:\stage1.running' -Force -ErrorAction SilentlyContinue
            Start-Process notepad.exe 'C:\diag.txt' | Out-Null
            Start-Sleep 45
            Restart-Computer -Force
            return
        }
        Log 'AD DS module still missing after the reboot'
    }
    $forest = @'
Import-Module ADDSDeployment -ErrorAction Stop
$dsrm = ConvertTo-SecureString 'Passw0rd2026' -AsPlainText -Force
Install-ADDSForest -DomainName 'Tahani445307276.test' -DomainNetbiosName 'TAHANI445307276' -InstallDns -NoRebootOnCompletion -Force -SafeModeAdministratorPassword $dsrm
'@
    Set-Content -Path 'C:\forest.ps1' -Value $forest -Encoding ASCII
    $pw64 = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    Log ('forest: launching ' + $pw64)
    & $pw64 -NoProfile -ExecutionPolicy Bypass -File 'C:\forest.ps1' *>> 'C:\forest.log'
    Log ('forest exit ' + $LASTEXITCODE)
    foreach ($l in (Get-Content 'C:\forest.log' -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Log ('forest log: ' + $l) }
    Set-Content -Path 'C:\stage1.done' -Value 'done'
    Remove-Item 'C:\stage1.running' -Force -ErrorAction SilentlyContinue
    Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\lab.bat" -Force -ErrorAction SilentlyContinue
    Log 'removed the startup batch'
    Start-Sleep 5
    Restart-Computer -Force
    return
}

if ($Stage -eq '2') {
    Start-Sleep 60
    try { Set-NetFirewallProfile -Profile Domain,Private,Public -Enabled False; Log 'firewall off stage2' } catch {}
    try { Set-Service DHCPServer -StartupType Automatic; Start-Service DHCPServer; Log 'dhcp service running' } catch { Log ("dhcp svc: " + $_.Exception.Message) }
    $dn = 'DC=Tahani445307276,DC=test'
    $ou = "OU=Tahani_445307276_OU,$dn"
    $dsrm = ConvertTo-SecureString $pw -AsPlainText -Force
    $ad = $false
    for ($k = 0; $k -lt 12; $k++) {
        try { Get-ADDomain -ErrorAction Stop | Out-Null; $ad = $true; Log 'AD reachable'; break } catch { Log 'waiting for AD'; Start-Sleep 30 }
    }
    if (-not $ad) { Log 'AD never came up, stopping stage 2'; return }
    try {
        if (-not (Get-ADOrganizationalUnit -Identity $ou -ErrorAction SilentlyContinue)) { New-ADOrganizationalUnit -Name 'Tahani_445307276_OU' -Path $dn -ProtectedFromAccidentalDeletion $false }
        Log 'ou ready'
    } catch { Log ('ou: ' + $_.Exception.Message) }
    foreach ($u in @('Arwa','Mustafa','Omar','Sara_445307276','Reem_445307276','Huda_445307276','Tahani_445307276_User')) {
        try {
            if (-not (Get-ADUser -Identity $u -ErrorAction SilentlyContinue)) {
                New-ADUser -Name $u -SamAccountName $u -Path $ou -AccountPassword $dsrm -Enabled $true
                Log ('user created ' + $u)
            }
        } catch { Log ('user ' + $u + ': ' + $_.Exception.Message) }
    }
    try {
        if (-not (Get-ADGroup -Identity 'Siham' -ErrorAction SilentlyContinue)) { New-ADGroup -Name 'Siham' -SamAccountName 'Siham' -GroupScope Global -GroupCategory Security -Path $ou }
        Add-ADGroupMember -Identity 'Siham' -Members 'Mustafa','Omar' -ErrorAction SilentlyContinue
        Log 'group ready'
    } catch { Log ('group: ' + $_.Exception.Message) }
    try {
        $b = New-Object byte[] 21
        for ($d = 0; $d -lt 7; $d++) { for ($h = 8; $h -lt 16; $h++) { $ix = $d * 24 + $h; $b[[math]::Floor($ix / 8)] = $b[[math]::Floor($ix / 8)] -bor (1 -shl ($ix % 8)) } }
        Set-ADUser -Identity 'Arwa' -Replace @{ logonHours = $b; logonWorkstations = 'PC1' }
        Log 'logon hours and workstation set'
    } catch { Log ('logon hours: ' + $_.Exception.Message) }
    try {
        $o = Get-ADOrganizationalUnit -Identity $ou
        $sid = (Get-ADUser 'Mustafa').SID
        $acl = Get-Acl ("AD:\" + $o.DistinguishedName)
        $rule = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($sid, 'ExtendedRight', 'Allow', [System.DirectoryServices.ActiveDirectoryRights]::ExtendedRight, [guid]'00299570-246d-11d0-a768-00aa006e0529')
        $acl.AddAccessRule($rule)
        Set-Acl -Path ("AD:\" + $o.DistinguishedName) -AclObject $acl
        Log 'delegation granted to Mustafa'
    } catch { Log ('delegation: ' + $_.Exception.Message) }
    try {
        Set-ADDefaultDomainPasswordPolicy -Identity 'Tahani445307276.test' -MinPasswordLength 8 -ComplexityEnabled $true
        Log 'password policy set'
    } catch { Log ("pw policy: " + $_.Exception.Message) }
    try {
        if (-not (Get-GPO -Name 'Tahani445307276_GPO' -ErrorAction SilentlyContinue)) {
            New-GPO -Name 'Tahani445307276_GPO' -ErrorAction Stop | Out-Null
            New-GPLink -Name 'Tahani445307276_GPO' -Target $ou | Out-Null
        }
        Set-GPRegistryValue -Name 'Tahani445307276_GPO' -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -ValueName 'NoRun' -Type DWord -Value 1 | Out-Null
        Set-GPRegistryValue -Name 'Tahani445307276_GPO' -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -ValueName 'NoControlPanel' -Type DWord -Value 1 | Out-Null
        Set-GPRegistryValue -Name 'Tahani445307276_GPO' -Key 'HKLM\Software\Policies\Microsoft\Windows\RemovableStorageDevices' -ValueName 'Deny_All' -Type DWord -Value 1 | Out-Null
        Log 'GPO created and settings written'
    } catch { Log ("GPO: " + $_.Exception.Message) }
    try {
        if (-not (Get-DhcpServerv4Scope -ScopeId 10.0.0.0 -ErrorAction SilentlyContinue)) {
            Add-DhcpServerv4Scope -Name 'Tahani445307276_Scope' -StartRange 10.0.0.100 -EndRange 10.0.0.200 -SubnetMask 255.255.255.0 -State Active -ErrorAction Stop
            Log 'dhcp scope created'
        }
        Add-DhcpServerInDC -DnsName 'DC.Tahani445307276.test' -IPAddress 10.0.0.1 -ErrorAction SilentlyContinue
        Set-DhcpServerv4OptionValue -ScopeId 10.0.0.0 -Router 10.0.0.1 -DnsServer 10.0.0.1 -DnsDomain 'Tahani445307276.test'
        Log 'dhcp options set'
    } catch { Log ("DHCP: " + $_.Exception.Message) }
    try { net user Administrator $pw | Out-Null; Log 'admin password set' } catch { Log 'admin pw failed' }
    Log 'stage 2 done'
    return
}
