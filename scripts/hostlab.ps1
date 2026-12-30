# Runs a lab straight on the real Windows Server host (no virtual machine needed).
# Used for the labs whose evidence does not require a domain: performance monitoring and backup.
param([Parameter(Mandatory)][int] $Lab)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

function Shot([string]$scenario, [string]$name, [string]$a1 = '', [string]$a2 = '') {
    $al = @('-ExecutionPolicy','Bypass','-File','C:\lab\capture.ps1','-Scenario',$scenario,'-Out',"C:\lab\shots\$name.png")
    if ($a1) { $al += @('-Arg1', ('"' + $a1 + '"')) }
    if ($a2) { $al += @('-Arg2', ('"' + $a2 + '"')) }
    $p = Start-Process powershell -ArgumentList $al -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(180000)) { Write-Host "shot $name timed out"; try { $p.Kill() } catch {} }
    if (Test-Path "C:\lab\shots\$name.png") { Write-Host "shot $name $((Get-Item "C:\lab\shots\$name.png").Length)" }
    else { Write-Host "shot $name MISSING" }
}

switch ($Lab) {
    10 {
        # a real disk workload so the monitors show activity while they are photographed
        New-Item -ItemType Directory -Force -Path 'C:\Lab10_Source','C:\Lab10_Destination' | Out-Null
        $f = 'C:\Lab10_Source\testdata.bin'
        if (-not (Test-Path $f)) { $fs = [System.IO.File]::Create($f); $fs.SetLength(600MB); $fs.Close() }
        $job = Start-Job { while ($true) { Copy-Item 'C:\Lab10_Source\testdata.bin' 'C:\Lab10_Destination\copy.bin' -Force } }
        Start-Sleep 3
        Shot 'taskmgr-perf3'     'lab10_1'
        Shot 'resmon-disk2'      'lab10_2'
        Shot 'perfmon-counters3' 'lab10_3'
        Shot 'eventvwr-system'   'lab10_4'
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    }
    8 {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
        New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Students','C:\Information_Systems_Department\Courses','C:\Information_Systems_Department\Reports' | Out-Null
        Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Students\students.txt' 'Student list - lab test file.'
        # a dedicated backup volume, exactly as the lab asks for
        $vhd = 'C:\lab\backupdisk.vhdx'
        if (-not (Test-Path $vhd)) { New-VHD -Path $vhd -SizeBytes 40GB -Dynamic | Out-Null }
        if (-not (Get-Volume -DriveLetter B -ErrorAction SilentlyContinue)) {
            $d = Mount-VHD -Path $vhd -Passthru | Get-Disk
            if ($d.PartitionStyle -eq 'RAW') {
                Initialize-Disk -Number $d.Number -PartitionStyle GPT
                $pt = New-Partition -DiskNumber $d.Number -UseMaximumSize -DriveLetter B
                Format-Volume -Partition $pt -FileSystem NTFS -NewFileSystemLabel 'BackupDisk' -Confirm:$false | Out-Null
            }
        }
        Shot 'feature-check' 'lab8_1'
        Shot 'cmd-command' 'lab8_2' 'wbadmin start backup -backupTarget:B: -include:C:\Information_Systems_Department -quiet' '120'
        Shot 'wbconsole' 'lab8_3' '' ''
        Remove-Item 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -Force
        Shot 'explorer-path' 'lab8_4' 'C:\Information_Systems_Department\Reports'
        Shot 'cmd-command' 'lab8_5' 'wbadmin get versions -backupTarget:B:' '30'
        $rec = "$v = (wbadmin get versions -backupTarget:B: | Select-String 'Version identifier').ToString().Split(':')[1].Trim(); " +
               "Write-Host ('Restoring version ' + $v); " +
               "wbadmin start recovery -version:$v -itemType:File -items:'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -recoveryTarget:'C:\Information_Systems_Department\Reports' -quiet; " +
               "Get-ChildItem 'C:\Information_Systems_Department\Reports'"
        Shot 'ps-command' 'lab8_6' $rec '60'
        Shot 'notepad-report' 'lab8_7'
    }

    0 {
        # promote the runner host itself to a domain controller and capture the DC-side consoles.
        # no guest VM is involved: Hyper-V guests never boot on this runner (heartbeat No Contact, cpu 0%).
        Install-WindowsFeature -Name AD-Domain-Services,DNS,GPMC,RSAT-ADDS,RSAT-DHCP,DHCP -IncludeManagementTools | Out-Null
        Import-Module ADDSDeployment
        $dsrm = ConvertTo-SecureString 'P@ssw0rd2026!' -AsPlainText -Force
        try {
            Install-ADDSForest -DomainName 'Tahani445307276.test' -DomainNetbiosName 'TAHANI445307276' `
                -InstallDns -NoRebootOnCompletion -Force -SafeModeAdministratorPassword $dsrm | Out-Null
            Write-Host 'forest install returned'
        } catch { Write-Host "forest install error: $($_.Exception.Message)" }
        foreach ($svc in 'NTDS','DNS','Netlogon') {
            try { Set-Service $svc -StartupType Automatic; Start-Service $svc -ErrorAction Stop; Write-Host "started $svc" }
            catch { Write-Host "svc $svc failed: $($_.Exception.Message)" }
        }
        Start-Sleep 20
        $adok = $false
        try { Get-ADDomain | Out-Null; $adok = $true; Write-Host 'AD REACHABLE' } catch { Write-Host "AD NOT reachable: $($_.Exception.Message)" }
        Shot 'ps-command' 'dom_0' "Get-Service NTDS,DNS,Netlogon | Format-Table Name,Status -AutoSize; try { Get-ADDomain | Format-List Name,DNSRoot,NetBIOSName } catch { Write-Host \"AD NOT REACHABLE: \" + `$_.Exception.Message }" '12'
        if ($adok) {
            $dn = 'DC=Tahani445307276,DC=test'
            try {
                New-ADOrganizationalUnit -Name 'Tahani_445307276_OU' -Path $dn -ProtectedFromAccidentalDeletion $false
                foreach ($u in @('Sara_445307276','Mustafa_445307276','Omar_445307276','Arwa_445307276')) {
                    New-ADUser -Name $u -SamAccountName $u -Path "OU=Tahani_445307276_OU,$dn" -AccountPassword $dsrm -Enabled $true
                }
                New-ADGroup -Name '_GroupB' -SamAccountName '_GroupB' -GroupScope Global -GroupCategory Security -Path "OU=Tahani_445307276_OU,$dn"
                Add-ADGroupMember -Identity '_GroupB' -Members 'Mustafa_445307276','Omar_445307276'
                Write-Host 'AD objects created'
            } catch { Write-Host "AD objects error: $($_.Exception.Message)" }
            try {
                New-GPO -Name '_GPO' | Out-Null
                New-GPLink -Name '_GPO' -Target "OU=Tahani_445307276_OU,$dn" | Out-Null
                Write-Host 'GPO created and linked'
            } catch { Write-Host "GPO error: $($_.Exception.Message)" }
            try {
                Add-DhcpServerv4Scope -Name 'Tahani445307276_Scope' -StartRange 10.0.0.100 -EndRange 10.0.0.200 -SubnetMask 255.255.255.0 -State Active
                Add-DhcpServerInDC -DnsName 'DC.Tahani445307276.test' -IPAddress 10.0.0.1
                Set-Service DHCPServer -StartupType Automatic; Start-Service DHCPServer
                Write-Host 'DHCP scope created and authorized'
            } catch { Write-Host "DHCP error: $($_.Exception.Message)" }
            Shot 'servermanager' 'dom_1'
            Shot 'aduc-ou'       'dom_2' 'Tahani445307276'
            Shot 'dhcp'          'dom_3' 'DC.Tahani445307276.test'
            Shot 'gpmc'          'dom_4' 'Tahani445307276.test' 'Tahani_445307276_OU'
        }
    }

    1 {
        # the real Windows Server 2022 the labs run on: sign-in and build proof, cropped to the window
        Shot 'servermanager2' 'lab1_7'
        Shot 'ps-command2'    'lab1_8' "cd C:\; Get-ComputerInfo | Select-Object WindowsProductName,WindowsVersion,OsBuildNumber,OsArchitecture | Format-List" '14'
    }
    12 {
        # only the perfmon figure for lab 10
        Shot 'perfmon-counters5' 'lab10_3'
    }

    18 {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
        New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Students','C:\Information_Systems_Department\Courses','C:\Information_Systems_Department\Reports' | Out-Null
        Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Students\students.txt' 'Student list - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Courses\courses.txt' 'Course list - lab test file.'
        $vhd = 'C:\lab\backupdisk.vhdx'
        if (-not (Test-Path $vhd)) { New-VHD -Path $vhd -SizeBytes 40GB -Dynamic | Out-Null }
        if (-not (Get-Volume -DriveLetter B -ErrorAction SilentlyContinue)) {
            $d = Mount-VHD -Path $vhd -Passthru | Get-Disk
            if ($d.PartitionStyle -eq 'RAW') {
                Initialize-Disk -Number $d.Number -PartitionStyle GPT
                $pt = New-Partition -DiskNumber $d.Number -UseMaximumSize -DriveLetter B
                Format-Volume -Partition $pt -FileSystem NTFS -NewFileSystemLabel 'BackupDisk' -Confirm:$false | Out-Null
            }
        }
        & powershell -ExecutionPolicy Bypass -File C:\lab\lab8gui.ps1
        Remove-Item 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -Force
        Shot 'explorer-path2' 'lab8_5' 'C:\Information_Systems_Department\Reports'
        Shot 'notepad-report2' 'lab8_7'
    }

    20 {
        # cheapest possible test: does a Hyper-V guest on this runner actually execute a bootable ISO?
        $iso = 'C:\lab\server2022.iso'
        New-Item -ItemType Directory -Force -Path 'C:\lab' | Out-Null
        if (-not (Test-Path $iso)) { curl.exe -sSL -o $iso 'https://go.microsoft.com/fwlink/?linkid=2195280' }
        $isoLen = (Get-Item $iso).Length
        Write-Host "iso bytes: $isoLen"
        $vhd = 'C:\lab\boottest.vhdx'
        if (Test-Path $vhd) { Remove-Item $vhd -Force }
        New-VHD -Path $vhd -SizeBytes 60GB -Dynamic | Out-Null
        $vmName = 'BootTest'
        if (Get-VM -Name $vmName -ErrorAction SilentlyContinue) { Stop-VM $vmName -TurnOff -Force; Remove-VM $vmName -Force }
        New-VM -Name $vmName -Generation 2 -MemoryStartupBytes 4GB -VHDPath $vhd -SwitchName (Get-VMSwitch | Select-Object -First 1).Name | Out-Null
        Set-VMProcessor $vmName -Count 2
        Add-VMDvdDrive $vmName -Path $iso
        $dvd = Get-VMDvdDrive $vmName
        Set-VMFirmware $vmName -EnableSecureBoot Off -FirstBootDevice $dvd
        Start-VM $vmName
        Write-Host "vm started at $(Get-Date -Format HH:mm:ss)"
        for ($i = 1; $i -le 14; $i++) {
            Start-Sleep 30
            $v = Get-VM $vmName
            $hb = ($v | Get-VMIntegrationService -Name 'Heartbeat').PrimaryStatusDescription
            $cpu = [math]::Round((Get-Counter "\Hyper-V Hypervisor Virtual Processor(_Total)\% Guest Run Time" -ErrorAction SilentlyContinue).CounterSamples[0].CookedValue, 1)
            $size = [math]::Round((Get-Item $vhd).Length / 1GB, 2)
            Write-Host ("t+{0}min state={1} heartbeat={2} cpu={3}% vhdx={4}GB" -f ($i*0.5), $v.State, $hb, $cpu, $size)
        }
        $v = Get-VM $vmName
        $hb = ($v | Get-VMIntegrationService -Name 'Heartbeat').PrimaryStatusDescription
        $size = [math]::Round((Get-Item $vhd).Length / 1GB, 2)
        if ($size -gt 2) { Write-Host "VERDICT: guest is installing (vhdx grew to $size GB)" }
        elseif ($hb -ne 'OK') { Write-Host "VERDICT: guest never started executing (vhdx $size GB, heartbeat $hb)" }
        else { Write-Host "VERDICT: heartbeat ok" }
    }

    21 {
        & powershell -ExecutionPolicy Bypass -File C:\lab\wbdiag.ps1
    }

    19 {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
        New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Students','C:\Information_Systems_Department\Courses','C:\Information_Systems_Department\Reports' | Out-Null
        Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Students\students.txt' 'Student list - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Courses\courses.txt' 'Course list - lab test file.'
        $vhd = 'C:\lab\backupdisk.vhdx'
        if (-not (Test-Path $vhd)) { New-VHD -Path $vhd -SizeBytes 40GB -Dynamic | Out-Null }
        if (-not (Get-Volume -DriveLetter B -ErrorAction SilentlyContinue)) {
            $d = Mount-VHD -Path $vhd -Passthru | Get-Disk
            if ($d.PartitionStyle -eq 'RAW') {
                Initialize-Disk -Number $d.Number -PartitionStyle GPT
                $pt = New-Partition -DiskNumber $d.Number -UseMaximumSize -DriveLetter B
                Format-Volume -Partition $pt -FileSystem NTFS -NewFileSystemLabel 'BackupDisk' -Confirm:$false | Out-Null
            }
        }
        Shot 'ps-crop' 'lab8_1' "Get-WindowsFeature Windows-Server-Backup | Format-Table Name,InstallState -AutoSize" '14'
        # run the backup itself (not photographed), then photograph its real results
        wbadmin start backup -backupTarget:B: -include:C:\Information_Systems_Department -quiet | Out-Null
        Start-Sleep 5
        Shot 'cmd-crop' 'lab8_2' 'wbadmin get versions -backupTarget:B:' '12'
        Shot 'wbconsole2'   'lab8_3'
        Remove-Item 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -Force
        Shot 'explorer-path2' 'lab8_5' 'C:\Information_Systems_Department\Reports'
        $rec = "$v = (wbadmin get versions -backupTarget:B: | Select-String 'Version identifier').ToString().Split(':')[1].Trim(); " +
               "wbadmin start recovery -version:$v -itemType:File -items:'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -recoveryTarget:'C:\Information_Systems_Department\Reports' -quiet; " +
               "Get-ChildItem 'C:\Information_Systems_Department\Reports' | Format-Table Name,Length"
        Shot 'ps-crop' 'lab8_6' $rec '45'
        Shot 'notepad-report2' 'lab8_7'
    }

    22 {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
        New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Students','C:\Information_Systems_Department\Courses','C:\Information_Systems_Department\Reports' | Out-Null
        Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Students\students.txt' 'Student list - lab test file.'
        Set-Content 'C:\Information_Systems_Department\Courses\courses.txt' 'Course list - lab test file.'
        $vhd = 'C:\lab\backupdisk.vhdx'
        if (-not (Test-Path $vhd)) { New-VHD -Path $vhd -SizeBytes 40GB -Dynamic | Out-Null }
        if (-not (Get-Volume -DriveLetter B -ErrorAction SilentlyContinue)) {
            $d = Mount-VHD -Path $vhd -Passthru | Get-Disk
            if ($d.PartitionStyle -eq 'RAW') {
                Initialize-Disk -Number $d.Number -PartitionStyle GPT
                $pt = New-Partition -DiskNumber $d.Number -UseMaximumSize -DriveLetter B
                Format-Volume -Partition $pt -FileSystem NTFS -NewFileSystemLabel 'BackupDisk' -Confirm:$false | Out-Null
            }
        }
        Shot 'ps-crop' 'lab8_1' "Get-WindowsFeature Windows-Server-Backup | Format-Table Name,InstallState -AutoSize" '14'
        wbadmin start backup -backupTarget:B: -include:C:\Information_Systems_Department -quiet | Out-Null
        Start-Sleep 5
        Shot 'cmd-crop' 'lab8_2' 'wbadmin get versions -backupTarget:B:' '12'
        Shot 'wbconsole2' 'lab8_3'
        Remove-Item 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -Force
        Shot 'explorer-crop' 'lab8_5' 'C:\Information_Systems_Department\Reports'
        $rec = "`$v = ((wbadmin get versions -backupTarget:B: | Select-String 'Version identifier') -replace '.*Version identifier:\s*','').Trim(); " +
               "Write-Host ('Recovering version ' + `$v); " +
               "wbadmin start recovery -version:`$v -itemType:File -items:'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -recoveryTarget:'C:\Information_Systems_Department\Reports' -quiet; " +
               "Get-ChildItem 'C:\Information_Systems_Department\Reports' | Format-Table Name,Length"
        Shot 'ps-crop' 'lab8_6' $rec '50'
        Shot 'notepad-crop' 'lab8_7'
    }
    default { throw "host lab $Lab is not defined" }
}
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
