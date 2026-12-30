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
        Shot 'taskmgr-perf'      'lab10_1'
        Shot 'resmon-disk'       'lab10_2'
        Shot 'perfmon-counters'  'lab10_3'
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
    default { throw "host lab $Lab is not defined" }
}
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
