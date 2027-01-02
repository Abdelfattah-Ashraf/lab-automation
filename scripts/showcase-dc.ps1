$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
}
"@
$log = 'C:\showcase.log'
function L($m) { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Find-El([string]$name, [string]$type, $scope = 'Descendants') {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    if ($type) { $t = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type); $c = New-Object System.Windows.Automation.AndCondition($c, $t) }
    return $root.FindFirst([System.Windows.Automation.TreeScope]::$scope, $c)
}
function Hold([int]$s, [string]$why) { L ("hold $s " + $why); Start-Sleep $s }
function Kill-App([string]$name) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object { try { $_.CloseMainWindow() | Out-Null } catch {} }
    Start-Sleep 3
}
function Focus-Win([string]$title) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$title*" } | Select-Object -First 1
    if (-not $p) { L "window $title missing"; return $false }
    try { [Win32]::ShowWindow($p.MainWindowHandle, 3) | Out-Null; [Win32]::SetForegroundWindow($p.MainWindowHandle) | Out-Null } catch { L "focus $title failed" }
    Start-Sleep 4
    return $true
}
function Open-Win([string]$exe, [string]$title, [int]$wait = 120) {
    Start-Process $exe | Out-Null
    for ($i = 0; $i -lt $wait; $i++) {
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$title*" } | Select-Object -First 1
        if ($p) { Start-Sleep 8; Focus-Win $title | Out-Null; L "opened $title"; return $p }
        Start-Sleep 1
    }
    L "window $title not found"
    return $null
}
function Expand([string]$name) {
    $n = Find-El $name 'TreeItem'
    if (-not $n) { L "node $name missing"; return $false }
    try { $n.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep 4; return $true } catch { L "expand $name failed"; return $false }
}
function Select-Node([string]$name) {
    $n = Find-El $name 'TreeItem'
    if (-not $n) { L "node $name missing"; return $false }
    try { $n.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4; return $true } catch { L "select $name failed"; return $false }
}
function Close-Popup([string]$title) {
    $w = Find-El $title 'Window'
    if (-not $w) { return }
    foreach ($n in @('OK','Close')) {
        $b = Find-El $n 'Button'
        if ($b) { try { $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); L "clicked $n in $title"; return } catch {} }
    }
}

L 'showcase start'
Kill-App 'notepad'
Kill-App 'cmd'
Start-Process 'notepad.exe' 'C:\diag.txt' | Out-Null
Start-Sleep 5
Hold 50 'diag on screen'
Kill-App 'notepad'

for ($w = 0; $w -lt 30; $w++) {
    $ok = $false
    try { Get-ADDomain -ErrorAction Stop | Out-Null; $ok = $true } catch {}
    if ($ok) {
        try { Get-ADOrganizationalUnit -Identity 'OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test' -ErrorAction Stop | Out-Null; L 'domain and ou present'; break } catch { L 'domain up, ou pending' }
    } else { L 'waiting for domain' }
    Start-Sleep 20
}
Start-Sleep 5

# 1. Server Manager dashboard
Start-Process 'C:\Windows\System32\ServerManager.exe' | Out-Null
Start-Sleep 25
Focus-Win 'Server Manager' | Out-Null
Close-Popup 'Server Manager'
Hold 60 'server manager dashboard'

# 2. ADUC with the OU and its users
Kill-App 'ServerManager'
Open-Win 'C:\Windows\System32\dsa.msc' 'Active Directory Users and Computers' | Out-Null
Close-Popup 'Active Directory Domain Services'
Expand 'Tahani445307276.test' | Out-Null
Expand 'Tahani_445307276_OU' | Out-Null
Select-Node 'Tahani_445307276_OU' | Out-Null
Hold 70 'ou with users'

# 3. Arwa: Logon Hours dialog
$u = Find-El 'Arwa' 'ListItem'
if ($u) {
    try { $u.SetFocus(); Start-Sleep 2 } catch {}
    try { $u.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { L 'invoke arwa failed' }
    Start-Sleep 4
    [System.Windows.Forms.SendKeys]::SendWait('^{TAB}'); Start-Sleep 2
    [System.Windows.Forms.SendKeys]::SendWait('^{TAB}'); Start-Sleep 3
    $btn = Find-El 'Logon Hours...' 'Button'
    if ($btn) {
        try { $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 5; Hold 70 'logon hours dialog' } catch { L 'logon hours invoke failed' }
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep 3
    } else { L 'logon hours button missing' }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep 3
} else { L 'arwa row missing' }

# 4. Computers container
Select-Node 'Computers' | Out-Null
Hold 50 'computers container'
Kill-App 'mmc'

# 5. Delegation: dsacls before, then removed
Start-Process 'cmd.exe' -ArgumentList '/c','dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" & pause' | Out-Null
Start-Sleep 12
Focus-Win 'cmd' | Out-Null
Hold 45 'dsacls before'
Kill-App 'cmd'
Start-Process 'cmd.exe' -ArgumentList '/c','dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" /R "TAHANI445307276\Mustafa" & timeout 15 & dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" & pause' | Out-Null
Start-Sleep 12
Focus-Win 'cmd' | Out-Null
Hold 75 'dsacls removal and after'
Kill-App 'cmd'

# 6. Group Policy Management
Open-Win 'C:\Windows\System32\gpmc.msc' 'Group Policy Management' | Out-Null
Expand 'Group Policy Management' | Out-Null
Expand 'Forest: Tahani445307276.test' | Out-Null
Expand 'Domains' | Out-Null
Expand 'Tahani445307276.test' | Out-Null
Select-Node 'Tahani_445307276_OU' | Out-Null
Hold 60 'gpo linked to ou'
Expand 'Group Policy Objects' | Out-Null
Select-Node 'Tahani445307276_GPO' | Out-Null
Hold 45 'gpo selected'
$tab = Find-El 'Settings' 'TabItem'
if ($tab) { try { $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 6 } catch { L 'settings tab failed' } }
Hold 70 'gpo settings'
Kill-App 'mmc'

# 7. DHCP console
Open-Win 'C:\Windows\System32\dhcpmgmt.msc' 'DHCP' | Out-Null
Expand 'dc.tahani445307276.test' | Out-Null
Expand 'IPv4' | Out-Null
Select-Node 'IPv4' | Out-Null
Hold 50 'ipv4 authorized'
$sc = Find-El 'Scope [10.0.0.0] Tahani445307276_Scope' 'TreeItem'
if (-not $sc) { $sc = Find-El 'Tahani445307276_Scope' 'TreeItem' }
if ($sc) {
    try { $sc.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep 4 } catch { L 'scope expand failed' }
    try { $sc.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch { L 'scope select failed' }
} else { L 'scope node missing' }
Hold 55 'scope selected'
$so = Find-El 'Scope Options' 'TreeItem'
if ($so) { try { $so.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch { L 'scope options select failed' } } else { L 'scope options missing' }
Hold 60 'scope options'
$al = Find-El 'Address Leases' 'TreeItem'
if ($al) { try { $al.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch {} }
Hold 40 'address leases'
Kill-App 'mmc'

# 8. DNS console
Open-Win 'C:\Windows\System32\dnsmgmt.msc' 'DNS' | Out-Null
Hold 40 'dns console'
Kill-App 'mmc'
L 'showcase done'
Set-Content -Path 'C:\showcase.done' -Value 'done'
