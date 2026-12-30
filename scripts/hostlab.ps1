# Runs a lab straight on the real Windows Server host (no virtual machine needed).
# Used for the labs whose evidence does not require a domain: performance monitoring and backup.
param([Parameter(Mandatory)][int] $Lab)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null

function Shot([string]$scenario, [string]$name, [string]$a1 = '', [int]$wait = 40) {
    $al = @('-ExecutionPolicy','Bypass','-File','C:\lab\capture.ps1','-Scenario',$scenario,'-Out',"C:\lab\shots\$name.png")
    if ($a1) { $al += @('-Arg1', $a1) }
    $p = Start-Process powershell -ArgumentList $al -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(180000)) { Write-Host "shot $name timed out"; try { $p.Kill() } catch {} }
    if (Test-Path "C:\lab\shots\$name.png") { Write-Host "shot $name $((Get-Item "C:\lab\shots\$name.png").Length)" }
    else { Write-Host "shot $name MISSING" }
}

switch ($Lab) {
    10 {
        Shot 'taskmgr'  'lab10_1'
        Shot 'resmon'   'lab10_2'
        Shot 'perfmon'  'lab10_3'
        Shot 'eventvwr' 'lab10_4'
    }
    8 {
        Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
        New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Students','C:\Information_Systems_Department\Courses','C:\Information_Systems_Department\Reports' | Out-Null
        Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.'
        Shot 'feature-check'   'lab8_1'
        Shot 'wb-backup-run'   'lab8_tmp'   '' 90
        Shot 'wb-backup-finish' 'lab8_tmp2' '' 200
        Shot 'explorer-path'   'lab8_5' 'C:\Information_Systems_Department\Reports'
        Shot 'wb-recover-run'  'lab8_tmp3' '' 90
        Shot 'notepad-report'  'lab8_7'
    }
    default { throw "host lab $Lab is not defined" }
}
Get-ChildItem C:\lab\shots | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
