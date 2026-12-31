param([string]$Out = 'C:\shots')
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$log = Join-Path $Out 'capture.log'
function L($m) { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Save([string]$name) {
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $bmp.Save((Join-Path $Out "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose(); L "saved $name"
}
function Find-El([string]$name, [string]$type) {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    if ($type) { $t = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type); $c = New-Object System.Windows.Automation.AndCondition($c, $t) }
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $c)
}
function Open([string]$exe, [string]$title, [int]$wait = 60) {
    Start-Process $exe | Out-Null
    for ($i = 0; $i -lt $wait; $i++) {
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$title*" } | Select-Object -First 1
        if ($p) { Start-Sleep 8; return $p }
        Start-Sleep 1
    }
    L "window $title not found"
    return $null
}
function Expand([string]$name) {
    $n = Find-El $name 'TreeItem'
    if (-not $n) { L "node $name missing"; return }
    try { $n.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep 3 } catch { L "expand $name failed" }
}
function SelectNode([string]$name) {
    $n = Find-El $name 'TreeItem'
    if (-not $n) { L "node $name missing"; return }
    try { $n.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 3 } catch { L "select $name failed" }
}

L 'start'
Start-Process 'C:\Windows\System32\ServerManager.exe' | Out-Null
Start-Sleep 40
Save 'lab2_servermanager'

$p = Open 'C:\Windows\System32\dsa.msc' 'Active Directory Users and Computers' 90
Expand 'Tahani445307276'
Start-Sleep 2
Expand 'Tahani_445307276_OU'
Start-Sleep 2
SelectNode 'Tahani_445307276_OU'
Save 'lab4_ou_users'
SelectNode 'Computers'
Save 'lab2_aduc_computers'
SelectNode 'Tahani_445307276_OU'
$u = Find-El 'Arwa' 'ListItem'
if ($u) { try { $u.SetFocus(); Start-Sleep 2 } catch {} }
Save 'lab3_user_selected'

$p = Open 'C:\Windows\System32\gpmc.msc' 'Group Policy Management' 90
Expand 'Group Policy Management'
Start-Sleep 1
Expand 'Forest: Tahani445307276.test'
Start-Sleep 1
Expand 'Domains'
Start-Sleep 1
Expand 'Tahani445307276.test'
Start-Sleep 2
SelectNode 'Tahani445307276.test'
Save 'lab6_gpmc'

$p = Open 'C:\Windows\System32\dhcpmgmt.msc' 'DHCP' 90
Expand 'dc.tahani445307276.test'
Start-Sleep 1
Expand 'IPv4'
Start-Sleep 2
Save 'lab9_dhcp'

$p = Open 'C:\Windows\System32\dnsmgmt.msc' 'DNS' 90
Start-Sleep 4
Save 'lab2_dns'

Start-Process 'cmd.exe' -ArgumentList '/c','ipconfig /all & hostname & pause'
Start-Sleep 8
Save 'lab2_ipconfig'
L 'done'
