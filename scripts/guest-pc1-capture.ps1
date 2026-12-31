param([string]$Out = 'C:\shots')
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$log = Join-Path $Out 'capture-pc1.log'
function L($m) { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
function Save([string]$name) {
    Start-Sleep 3
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $bmp.Save((Join-Path $Out "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose(); L "saved $name"
}
function Cmd([string]$line, [string]$name) {
    $p = Start-Process 'cmd.exe' -ArgumentList '/c',"$line & pause" -PassThru
    Start-Sleep 25
    Save $name
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    Get-Process cmd -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
}
L 'start'
Cmd 'ipconfig /all' 'lab9_client_ip'
Cmd 'net accounts' 'lab6_net_accounts'
Cmd 'gpupdate /force' 'lab6_gpupdate'
Cmd 'gpresult /r' 'lab6_gpresult'
# restriction 1: Run removed from the Start menu, Control Panel blocked
Start-Process 'control.exe' | Out-Null
Start-Sleep 12
Save 'lab6_restriction_controlpanel'
Start-Sleep 2
Start-Process 'explorer.exe' '\\DC\Information_Systems_Department' | Out-Null
Start-Sleep 20
Save 'lab7_client_share'
L 'done'
