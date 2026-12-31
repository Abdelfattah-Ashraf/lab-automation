$ErrorActionPreference = 'Continue'
$log = 'C:\showcase-pc1.log'
function L($m) { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
L ('user ' + $env:USERNAME)

function Run-Cmd([string]$line, [int]$hold, [string]$why) {
    $p = Start-Process 'cmd.exe' -ArgumentList '/k',"$line" -PassThru
    L ("cmd " + $why)
    Start-Sleep $hold
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Get-Process cmd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 3
}

Run-Cmd 'ipconfig /all' 55 'ipconfig'
Run-Cmd 'net accounts' 45 'net accounts'
Run-Cmd 'gpupdate /force' 60 'gpupdate'
Run-Cmd 'gpresult /r' 65 'gpresult'
Run-Cmd 'gpresult /r /scope:user | more' 55 'gpresult user'

# restriction: Control Panel blocked
Start-Process 'control.exe' | Out-Null
Start-Sleep 12
L 'control panel attempt'
Start-Sleep 45
Get-Process control -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# restriction: Run removed from the Start menu
Start-Process 'powershell' -ArgumentList '-NoExit','-Command','"Start menu: Run command check"; (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer").NoRun' -WindowStyle Normal | Out-Null
Start-Sleep 40
L 'norun check'

# share access from the client
Start-Process 'explorer.exe' '\\DC\Information_Systems_Department' | Out-Null
Start-Sleep 40
L 'share opened'
Set-Content -Path 'C:\showcase.done' -Value 'done'
L 'showcase done'
