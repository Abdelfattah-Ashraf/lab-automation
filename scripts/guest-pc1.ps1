param([string]$Stage = '1')
$ErrorActionPreference = 'Continue'
$pw = 'Passw0rd2026'
function Log($m) { Add-Content -Path 'C:\guest-pc1.log' -Value ((Get-Date -Format 'HH:mm:ss') + ' stage ' + $Stage + ' ' + $m) }
$k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
function LocalLogon {
    Set-ItemProperty $k -Name AutoAdminLogon -Value '1'
    Set-ItemProperty $k -Name DefaultUserName -Value 'Administrator'
    Set-ItemProperty $k -Name DefaultPassword -Value $pw
    Set-ItemProperty $k -Name DefaultDomainName -Value $env:COMPUTERNAME
    Remove-ItemProperty $k -Name AutoLogonCount -ErrorAction SilentlyContinue
}
Log 'start'

if ($Stage -eq '1') {
    LocalLogon
    try { Rename-Computer -NewName 'PC1' -Force -ErrorAction Stop; Log 'renamed to PC1' } catch { Log ("rename: " + $_.Exception.Message) }
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name pcstage2 -Value ('powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 2')
    Restart-Computer -Force
    return
}

if ($Stage -eq '2') {
    LocalLogon
    Start-Sleep 60
    for ($i = 0; $i -lt 30; $i++) {
        if (Test-NetConnection -ComputerName 10.0.0.1 -Port 389 -InformationLevel Quiet -WarningAction SilentlyContinue) { Log 'dc ldap reachable'; break }
        Log 'waiting for dc'; Start-Sleep 30
    }
    try { Set-NetFirewallProfile -Profile Domain,Private,Public -Enabled False; Log 'firewall off' } catch {}
    try { Set-NetConnectionProfile -NetworkCategory Private -ErrorAction SilentlyContinue } catch {}
    $an = (Get-NetAdapter -Physical | Select-Object -First 1).Name
    Set-DnsClientServerAddress -InterfaceAlias $an -ServerAddresses 10.0.0.1 -ErrorAction SilentlyContinue
    for ($j = 0; $j -lt 6; $j++) {
        ipconfig /renew | Out-Null
        $ip = (Get-NetIPAddress -InterfaceAlias $an -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '169.254*' } | Select-Object -First 1).IPAddress
        Log ("lease " + $ip)
        if ($ip) { break }
        Start-Sleep 20
    }
    try { Log ('dns ' + (Resolve-DnsName Tahani445307276.test -ErrorAction Stop | Select-Object -First 1).Name) } catch { Log 'dns lookup failed' }
    $cred = New-Object System.Management.Automation.PSCredential('TAHANI445307276\Administrator', (ConvertTo-SecureString $pw -AsPlainText -Force))
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name pcstage3 -Value ('powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 3')
    try {
        Add-Computer -DomainName 'Tahani445307276.test' -Credential $cred -OUPath 'OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test' -Restart -Force -ErrorAction Stop
        Log 'join requested'
    } catch { Log ("join: " + $_.Exception.Message) }
    return
}

if ($Stage -eq '3') {
    Start-Sleep 120
    for ($i = 0; $i -lt 10; $i++) {
        $d = (Get-WmiObject Win32_ComputerSystem).Domain
        if ($d -eq 'Tahani445307276.test') { Log 'joined'; break }
        Log ("domain: " + $d); Start-Sleep 30
    }
    # sign in as the lab test user so the user-scoped policies apply
    Set-ItemProperty $k -Name AutoAdminLogon -Value '1'
    Set-ItemProperty $k -Name DefaultUserName -Value 'Tahani_445307276_User'
    Set-ItemProperty $k -Name DefaultPassword -Value $pw
    Set-ItemProperty $k -Name DefaultDomainName -Value 'TAHANI445307276'
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name pcstage4 -Value ('powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 4')
    Log 'switching to test user, rebooting'
    Restart-Computer -Force
    return
}

if ($Stage -eq '4') {
    Start-Sleep 60
    Log ('user: ' + $env:USERNAME)
    Start-Process 'powershell' -ArgumentList '-ExecutionPolicy','Bypass','-File','C:\guest-pc1-capture.ps1' -WindowStyle Minimized
    Log 'capture started'
}
