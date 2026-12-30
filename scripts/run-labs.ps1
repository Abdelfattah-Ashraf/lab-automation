# run-labs.ps1 - configures every lab inside the guests and captures the real screenshots.
# Runs on the runner after stage1 (DC) and stage2 (PC1) have finished.
param(
    [string]$FN = 'Tahani',
    [string]$ID = '445302729',
    [string]$SafeModePassword = 'P@ssw0rd2026!'
)
$ErrorActionPreference = 'Stop'
. C:\lab\lib.ps1

$Domain   = "$($FN.ToLower())$ID.test"
$Netbios  = "$($FN.ToUpper())$ID"
$OU4      = "$FN$ID"              # Lab 4: YourName_UniversityID
$OU5      = "$FN$ID_OU"           # Lab 5: FirstName_FullID_OU
$User3    = "$FN`_$ID"            # Lab 3: YourName_ID
$User6    = "$FN`_$ID`_User"      # Lab 6
$Group5   = "$FN`_$ID`_GroupB"    # Lab 5
$GPO5     = "$FN`_$ID`_GPO"       # Lab 5 / 6
$Marker   = "NA-$FN-$ID-Code"

$log = @()
function Log($m) { Write-Host $m; $script:log += $m }

# ------------------------------------------------------------------ DC work
$dc = Get-GuestSession 'DC' 'Administrator'
Log "connected to DC"

Invoke-Command -Session $dc -ScriptBlock {
    param($OU4,$OU5,$User3,$User6,$Group5,$GPO5,$Domain,$Netbios,$ID,$Pwd)
    Import-Module ActiveDirectory
    Import-Module GroupPolicy
    $dn = (Get-ADDomain).DistinguishedName

    # ---- Lab 3: user with logon hours and workstation restriction ----
    if (-not (Get-ADUser $User3 -ErrorAction SilentlyContinue)) {
        New-ADUser -Name $User3 -SamAccountName $User3 -UserPrincipalName "$User3@$Domain" `
            -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
    }
    $hours = New-Object byte[] 21
    for ($d = 0; $d -lt 7; $d++) { for ($h = 8; $h -lt 16; $h++) {
        $bit = $d * 24 + $h
        $hours[[math]::Floor($bit / 8)] = $hours[[math]::Floor($bit / 8)] -bor (1 -shl ($bit % 8)) } }
    Set-ADUser $User3 -LogonHours $hours -LogonWorkstations 'PC1'

    # ---- Lab 4: OU + Arwa/Mustafa/Omar + group Siham + delegation ----
    if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$OU4'" -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name $OU4 -Path $dn -ProtectedFromAccidentalDeletion $false
    }
    $ou4dn = "OU=$OU4,$dn"
    foreach ($u in 'Arwa','Mustafa','Omar') {
        if (-not (Get-ADUser $u -ErrorAction SilentlyContinue)) {
            New-ADUser -Name $u -SamAccountName $u -Path $ou4dn `
                -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
        }
    }
    if (-not (Get-ADGroup Siham -ErrorAction SilentlyContinue)) {
        New-ADGroup -Name Siham -GroupScope Global -GroupCategory Security -Path $ou4dn
    }
    dsacls $ou4dn /I:S /G "$Netbios\Mustafa:CA;Reset Password;user" | Out-Null
    dsacls $ou4dn /I:S /G "$Netbios\Mustafa:WP;pwdLastSet;user"     | Out-Null

    # ---- Lab 5: OU5 + Sara/Reem/Huda + GroupB + delegation to Reem ----
    if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$OU5'" -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name $OU5 -Path $dn -ProtectedFromAccidentalDeletion $false
    }
    $ou5dn = "OU=$OU5,$dn"
    foreach ($u in "Sara_$ID","Reem_$ID","Huda_$ID") {
        if (-not (Get-ADUser $u -ErrorAction SilentlyContinue)) {
            New-ADUser -Name $u -SamAccountName $u -Path $ou5dn `
                -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
        }
    }
    if (-not (Get-ADGroup $Group5 -ErrorAction SilentlyContinue)) {
        New-ADGroup -Name $Group5 -GroupScope Global -GroupCategory Security -Path $ou5dn
    }
    Add-ADGroupMember -Identity $Group5 -Members "Sara_$ID","Huda_$ID"
    dsacls $ou5dn /I:S /G "$Netbios\Reem_$ID`:CA;Reset Password;user" | Out-Null
    dsacls $ou5dn /I:S /G "$Netbios\Reem_$ID`:WP;pwdLastSet;user"     | Out-Null

    # ---- Lab 6: user in OU5 + PC1 moved into OU5 ----
    if (-not (Get-ADUser $User6 -ErrorAction SilentlyContinue)) {
        New-ADUser -Name $User6 -SamAccountName $User6 -Path $ou5dn `
            -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
    }
    $pc = Get-ADComputer -Filter "Name -eq 'PC1'" -ErrorAction SilentlyContinue
    if ($pc) { Move-ADObject -Identity $pc.DistinguishedName -TargetPath $ou5dn }

    # ---- GPO (Lab 5 + Lab 6 policies) ----
    if (-not (Get-GPO -Name $GPO5 -ErrorAction SilentlyContinue)) { New-GPO -Name $GPO5 | Out-Null }
    $links = (Get-GPInheritance -Target $ou5dn).GpoLinks.DisplayName
    if ($links -notcontains $GPO5) { New-GPLink -Name $GPO5 -Target $ou5dn | Out-Null }
    $k = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
    Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoControlPanel' -Type DWord -Value 1 | Out-Null
    Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoRun'          -Type DWord -Value 1 | Out-Null
    Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoClose'        -Type DWord -Value 1 | Out-Null
    Set-GPRegistryValue -Name $GPO5 -Key 'HKLM\Software\Policies\Microsoft\Windows\RemovableStorageDevices' `
        -ValueName 'Deny_All' -Type DWord -Value 1 | Out-Null

    # ---- Lab 7: departmental folder + share + NTFS ----
    $root = 'C:\Information_Systems_Department'
    foreach ($sub in 'Students','Courses','Reports') {
        New-Item -ItemType Directory -Path "$root\$sub" -Force | Out-Null
        Set-Content -Path "$root\$sub\$($sub)_test.txt" -Value "Test file for $sub."
    }
    Set-Content -Path "$root\Reports\Monthly_Report.txt" -Value 'Monthly report - lab test file.'
    if (-not (Get-SmbShare -Name Information_Systems_Department -ErrorAction SilentlyContinue)) {
        New-SmbShare -Name Information_Systems_Department -Path $root -FullAccess 'Domain Admins' -ChangeAccess 'Domain Users' | Out-Null
    }
    icacls $root /inheritance:d | Out-Null
    icacls $root /grant 'Domain Admins:(OI)(CI)F' | Out-Null
    icacls $root /grant 'Domain Users:(OI)(CI)M'  | Out-Null

    # ---- Lab 9: DHCP ----
    Install-WindowsFeature -Name DHCP -IncludeManagementTools | Out-Null
    if (-not (Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
        Add-DhcpServerv4Scope -Name 'Lab Scope' -StartRange 10.0.0.100 -EndRange 10.0.0.200 `
            -SubnetMask 255.255.255.0 -State Active | Out-Null
    }
    Set-DhcpServerv4OptionValue -ScopeId 10.0.0.0 -Router 10.0.0.1 -DnsServer 10.0.0.1 -DnsDomain $Domain
    Add-DhcpServerInDC -DnsName "dc.$Domain" -IPAddress 10.0.0.1 -ErrorAction SilentlyContinue
    Restart-Service dhcpserver -Force -ErrorAction SilentlyContinue

    # ---- Lab 8: Windows Server Backup feature + backup disk ----
    Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
    'dc configured'
} -ArgumentList $OU4,$OU5,$User3,$User6,$Group5,$GPO5,$Domain,$Netbios,$ID,$SafeModePassword | ForEach-Object { Log $_ }

# copy the capture script into the guests
Copy-ToGuest 'DC' 'Administrator' 'C:\lab\capture.ps1' 'C:\lab\capture.ps1'
Copy-ToGuest 'PC1' 'LabUser' 'C:\lab\capture.ps1' 'C:\lab\capture.ps1'
Log 'capture.ps1 copied to both guests'

# ------------------------------------------------------------------ screenshots: DC
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

Get-Shot 'DC' 'Administrator' 'servermanager' 'lab2_servermanager' -wait 45
Get-Shot 'DC' 'Administrator' 'aduc-computers' 'lab2_aduc_computers' $Domain -wait 45
Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab4_ou_users' $OU4 -wait 45
Get-Shot 'DC' 'Administrator' 'gpmc' 'lab6_gpo_linked' $Domain $OU5 -wait 60
Get-Shot 'DC' 'Administrator' 'dhcp' 'lab9_dhcp' 'dc.'+$Domain -wait 60
Get-Shot 'DC' 'Administrator' 'wbadmin' 'lab8_wsb' -wait 60
Get-Shot 'DC' 'Administrator' 'explorer-path' 'lab7_folder' 'C:\Information_Systems_Department' -wait 30
Get-Shot 'DC' 'Administrator' 'taskmgr' 'lab10_taskmgr' -wait 40
Get-Shot 'DC' 'Administrator' 'perfmon' 'lab10_perfmon' -wait 45
Get-Shot 'DC' 'Administrator' 'eventvwr' 'lab10_eventvwr' -wait 45

# ------------------------------------------------------------------ client work + shots
$pc = Get-GuestSession 'PC1' 'LabUser'
Invoke-Command -Session $pc -ScriptBlock {
    gpupdate /force | Out-Null
    Start-Sleep 5
} | Out-Null
Log 'gpupdate ran on PC1'

Get-Shot 'PC1' 'LabUser' 'cmd-command' 'lab6_gpresult' 'gpresult /r' -wait 40
Get-Shot 'PC1' 'LabUser' 'cmd-command' 'lab9_ipconfig' 'ipconfig /release & ipconfig /renew & ipconfig /all' -wait 60
Get-Shot 'PC1' 'LabUser' 'explorer-path' 'lab7_share_from_client' "\\DC\Information_Systems_Department" -wait 30

Log 'done'
$log -join "`n" | Out-File -Encoding utf8 -Append $env:GITHUB_STEP_SUMMARY
