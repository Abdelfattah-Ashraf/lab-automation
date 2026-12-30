# run-lab.ps1 - builds one lab's evidence on its own runner. Called with -Lab <n>.
param(
    [Parameter(Mandatory)] [int] $Lab,
    [string] $FN = 'Tahani',
    [string] $ID = '445307276',
    [string] $SafeModePassword = 'P@ssw0rd2026!'
)
$ErrorActionPreference = 'Stop'
. C:\lab\lib.ps1

$Domain  = "$($FN.ToLower())$ID.test"
$Netbios = "$($FN.ToUpper())$ID"
$OU4     = "$FN$ID"
$OU5     = "$FN`_$ID`_OU"
$User3   = "$FN`_$ID"
$User6   = "$FN`_$ID`_User"
$Group5  = "$FN`_$ID`_GroupB"
$GPO5    = "$FN`_$ID`_GPO"

$needsClient = $Lab -in 2,3,5,6,7,9
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

# ---------------------------------------------------------------- DC configuration
$dc = Get-GuestSession 'DC' 'Administrator'
Invoke-Command -Session $dc -ScriptBlock {
    param($Lab,$OU4,$OU5,$User3,$User6,$Group5,$GPO5,$Domain,$Netbios,$ID,$Pwd)
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue
    Import-Module GroupPolicy -ErrorAction SilentlyContinue
    $dn = (Get-ADDomain).DistinguishedName

    if ($Lab -in 2,3) {
        if (-not (Get-ADUser $User3 -ErrorAction SilentlyContinue)) {
            New-ADUser -Name $User3 -SamAccountName $User3 -UserPrincipalName "$User3@$Domain" `
                -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
        }
        $hours = New-Object byte[] 21
        for ($d = 0; $d -lt 7; $d++) { for ($h = 8; $h -lt 16; $h++) {
            $bit = $d * 24 + $h
            $hours[[math]::Floor($bit / 8)] = $hours[[math]::Floor($bit / 8)] -bor (1 -shl ($bit % 8)) } }
        Set-ADUser $User3 -LogonHours $hours -LogonWorkstations 'PC1'
    }

    if ($Lab -eq 4) {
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
        Add-ADGroupMember -Identity Siham -Members 'Arwa','Omar' -ErrorAction SilentlyContinue
        dsacls $ou4dn /I:S /G "$Netbios\Mustafa:CA;Reset Password;user" | Out-Null
        dsacls $ou4dn /I:S /G "$Netbios\Mustafa:WP;pwdLastSet;user"     | Out-Null
    }

    if ($Lab -in 5,6,7,8) {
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
        Add-ADGroupMember -Identity $Group5 -Members "Sara_$ID","Huda_$ID" -ErrorAction SilentlyContinue
        if (-not (Get-ADUser $User6 -ErrorAction SilentlyContinue)) {
            New-ADUser -Name $User6 -SamAccountName $User6 -Path $ou5dn `
                -AccountPassword (ConvertTo-SecureString $Pwd -AsPlainText -Force) -Enabled $true
        }
    }

    if ($Lab -in 5,6) {
        dsacls "OU=$OU5,$dn" /I:S /G "$Netbios\Reem_$ID`:CA;Reset Password;user" | Out-Null
        dsacls "OU=$OU5,$dn" /I:S /G "$Netbios\Reem_$ID`:WP;pwdLastSet;user"     | Out-Null
        if (-not (Get-GPO -Name $GPO5 -ErrorAction SilentlyContinue)) { New-GPO -Name $GPO5 | Out-Null }
        $links = (Get-GPInheritance -Target "OU=$OU5,$dn").GpoLinks.DisplayName
        if ($links -notcontains $GPO5) { New-GPLink -Name $GPO5 -Target "OU=$OU5,$dn" | Out-Null }
        $k = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoControlPanel' -Type DWord -Value 1 | Out-Null
        Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoRun'          -Type DWord -Value 1 | Out-Null
        Set-GPRegistryValue -Name $GPO5 -Key $k -ValueName 'NoClose'        -Type DWord -Value 1 | Out-Null
        Set-GPRegistryValue -Name $GPO5 -Key 'HKLM\Software\Policies\Microsoft\Windows\RemovableStorageDevices' `
            -ValueName 'Deny_All' -Type DWord -Value 1 | Out-Null
    }

    if ($Lab -in 7,8) {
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
    }

    if ($Lab -eq 8) {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
    }

    if ($Lab -eq 9) {
        Install-WindowsFeature -Name DHCP -IncludeManagementTools | Out-Null
        if (-not (Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
            Add-DhcpServerv4Scope -Name 'Lab Scope' -StartRange 10.0.0.100 -EndRange 10.0.0.200 `
                -SubnetMask 255.255.255.0 -State Active | Out-Null
        }
        Set-DhcpServerv4OptionValue -ScopeId 10.0.0.0 -Router 10.0.0.1 -DnsServer 10.0.0.1 -DnsDomain $Domain
        Add-DhcpServerInDC -DnsName "dc.$Domain" -IPAddress 10.0.0.1 -ErrorAction SilentlyContinue
        Restart-Service dhcpserver -Force -ErrorAction SilentlyContinue
    }

    if ($Lab -eq 10) {
        New-Item -ItemType Directory -Force -Path 'C:\Lab10_Source','C:\Lab10_Destination' | Out-Null
        $f = 'C:\Lab10_Source\testdata.bin'
        $fs = [System.IO.File]::Create($f); $fs.SetLength(800MB); $fs.Close()
    }

    'dc configured'
} -ArgumentList $Lab,$OU4,$OU5,$User3,$User6,$Group5,$GPO5,$Domain,$Netbios,$ID,$SafeModePassword | ForEach-Object { Write-Host $_ }

Copy-ToGuest 'DC' 'Administrator' 'C:\lab\capture.ps1' 'C:\lab\capture.ps1'

# ---------------------------------------------------------------- captures
switch ($Lab) {
    2 {
        Get-Shot 'DC' 'Administrator' 'servermanager' 'lab2_1' -wait 45
        Get-Shot 'DC' 'Administrator' 'aduc-computers' 'lab2_2' $Domain -wait 45
        Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab2_3' 'Users' -wait 45
    }
    3 {
        Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab3_1' 'Users' -wait 45
        Get-Shot 'DC' 'Administrator' 'logon-hours' 'lab3_2' $User3 -wait 60
        Get-Shot 'DC' 'Administrator' 'logon-workstations' 'lab3_3' $User3 -wait 60
    }
    4 {
        Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab4_1' $OU4 -wait 45
        Get-Shot 'DC' 'Administrator' 'group-members' 'lab4_2' 'Siham' -wait 60
        Get-Shot 'DC' 'Administrator' 'ou-security' 'lab4_3' $OU4 -wait 60
        Get-Shot 'DC' 'Administrator' 'ou-security' 'lab4_4' $OU4 -wait 60
    }
    5 {
        Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab5_1' $OU5 -wait 45 -marker
        Get-Shot 'DC' 'Administrator' 'group-members' 'lab5_2' $Group5 -wait 60 -marker
        Get-Shot 'DC' 'Administrator' 'ou-security' 'lab5_3' $OU5 -wait 60 -marker
        Get-Shot 'DC' 'Administrator' 'gpmc' 'lab5_4' $Domain $OU5 -wait 60 -marker
        Set-ClientAutoLogon -User "Sara_$ID" -Netbios $Netbios -Password $SafeModePassword
        Get-Shot 'PC1' "$Netbios\Sara_$ID" 'cmd-command' 'lab5_5' 'gpupdate /force & gpresult /r' -wait 70 -marker
        Get-Shot 'PC1' "$Netbios\Sara_$ID" 'controlpanel' 'lab5_6' -wait 40 -marker
    }
    6 {
        Get-Shot 'DC' 'Administrator' 'aduc-ou' 'lab6_1' $OU5 -wait 45
        Get-Shot 'DC' 'Administrator' 'gpmc' 'lab6_2' $Domain $OU5 -wait 60
        Get-Shot 'DC' 'Administrator' 'gpmc' 'lab6_3' $Domain $OU5 -wait 60
        Set-ClientAutoLogon -User "Sara_$ID" -Netbios $Netbios -Password $SafeModePassword
        Get-Shot 'PC1' "$Netbios\Sara_$ID" 'cmd-command' 'lab6_4' 'gpupdate /force' -wait 60
        Get-Shot 'PC1' "$Netbios\Sara_$ID" 'cmd-command' 'lab6_5' 'gpresult /r' -wait 60
        Get-Shot 'PC1' "$Netbios\Sara_$ID" 'controlpanel' 'lab6_6' -wait 40
    }
    7 {
        Get-Shot 'DC' 'Administrator' 'explorer-path' 'lab7_1' 'C:\Information_Systems_Department' -wait 30
        Get-Shot 'DC' 'Administrator' 'share-advanced' 'lab7_2' 'C:\Information_Systems_Department' -wait 45
        Get-Shot 'DC' 'Administrator' 'share-permissions' 'lab7_3' 'C:\Information_Systems_Department' -wait 45
        Get-Shot 'DC' 'Administrator' 'ntfs-advanced' 'lab7_4' 'C:\Information_Systems_Department' -wait 45
        Get-Shot 'PC1' 'LabUser' 'explorer-path' 'lab7_5' '\\DC\Information_Systems_Department' -wait 35
    }
    8 {
        Get-Shot 'DC' 'Administrator' 'feature-check' 'lab8_1' -wait 45
        Get-Shot 'DC' 'Administrator' 'wb-backup-run' 'lab8_tmp' -wait 90
        Get-Shot 'DC' 'Administrator' 'wb-backup-finish' 'lab8_tmp2' -wait 200
        # delete the test file to simulate loss, then show the folder without it
        $dc2 = Get-GuestSession 'DC' 'Administrator'
        Invoke-Command -Session $dc2 -ScriptBlock { Remove-Item 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -Force -ErrorAction SilentlyContinue }
        Remove-PSSession $dc2
        Get-Shot 'DC' 'Administrator' 'explorer-path' 'lab8_5' 'C:\Information_Systems_Department\Reports' -wait 30
        Get-Shot 'DC' 'Administrator' 'wb-recover-run' 'lab8_tmp3' -wait 90
        Get-Shot 'DC' 'Administrator' 'notepad-report' 'lab8_7' -wait 30
        foreach ($pair in @(@('lab8_f','lab8_2'), @('lab8_g','lab8_3'), @('lab8_i','lab8_4'), @('lab8_j','lab8_6'))) {
            $src = "C:\lab\shots\$($pair[0]).png"; $dst = "C:\lab\shots\$($pair[1]).png"
            if (Test-Path $src) { Copy-Item $src $dst -Force }
        }
        Remove-Item 'C:\lab\shots\lab8_tmp*.png','C:\lab\shots\lab8_a.png','C:\lab\shots\lab8_b.png','C:\lab\shots\lab8_c.png','C:\lab\shots\lab8_d.png','C:\lab\shots\lab8_e.png','C:\lab\shots\lab8_g.png','C:\lab\shots\lab8_h.png','C:\lab\shots\lab8_i.png','C:\lab\shots\lab8_j.png','C:\lab\shots\lab8_k.png' -Force -ErrorAction SilentlyContinue
    }
    9 {
        Get-Shot 'DC' 'Administrator' 'dhcp' 'lab9_1' 'dc.'+$Domain -wait 60
        Get-Shot 'DC' 'Administrator' 'dhcp' 'lab9_2' 'dc.'+$Domain -wait 60
        Get-Shot 'DC' 'Administrator' 'dhcp-options' 'lab9_3' 'dc.'+$Domain -wait 60
        Get-Shot 'DC' 'Administrator' 'dhcp' 'lab9_4' 'dc.'+$Domain -wait 60
        Get-Shot 'PC1' 'LabUser' 'cmd-command' 'lab9_5' 'ipconfig /release & ipconfig /renew & ipconfig /all' -wait 60
    }
    10 {
        Get-Shot 'DC' 'Administrator' 'taskmgr' 'lab10_1' -wait 40
        Get-Shot 'DC' 'Administrator' 'resmon' 'lab10_2' -wait 40
        Get-Shot 'DC' 'Administrator' 'perfmon' 'lab10_3' -wait 45
        Get-Shot 'DC' 'Administrator' 'eventvwr' 'lab10_4' -wait 45
    }
}
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
