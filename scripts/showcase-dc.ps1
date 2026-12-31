$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$log = 'C:\showcase.log'
function L($m) { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) }
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Find-El([string]$name, [string]$type, $scope = 'Descendants') {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    if ($type) { $t = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type); $c = New-Object System.Windows.Automation.AndCondition($c, $t) }
    return $root.FindFirst([System.Windows.Automation.TreeScope]::$scope, $c)
}
function Hold([int]$s, [string]$why) { L ("hold $s " + $why); Start-Sleep $s }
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
function Open-Win([string]$exe, [string]$title, [int]$wait = 120) {
    Start-Process $exe | Out-Null
    for ($i = 0; $i -lt $wait; $i++) {
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$title*" } | Select-Object -First 1
        if ($p) { Start-Sleep 10; L "window $title up"; return $p }
        Start-Sleep 1
    }
    L "window $title not found"
    return $null
}

L 'showcase start'
for ($w = 0; $w -lt 75; $w++) {
    $ok = $false
    try { Get-ADDomain -ErrorAction Stop | Out-Null; $ok = $true } catch {}
    if ($ok) {
        try { Get-ADOrganizationalUnit -Identity 'OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test' -ErrorAction Stop | Out-Null; L 'domain and ou present'; break } catch { L 'domain up, ou pending' }
    } else { L 'waiting for domain' }
    Start-Sleep 20
}
Start-Sleep 10
Start-Process 'notepad.exe' 'C:\guest-dc.log' | Out-Null
Start-Sleep 5
Hold 45 'stage 1 log on screen'
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.SendKeys]::SendWait('%{F4}')
Start-Sleep 3

function Close-Popup([string]$title) {
    $w = Find-El $title 'Window'
    if (-not $w) { return }
    $cb = Find-El "Don't show this message again" 'CheckBox'
    if ($cb) { try { $cb.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); L "toggled checkbox in $title" } catch { L "toggle failed in $title" } }
    foreach ($n in @('Close','OK')) {
        $b = Find-El $n 'Button'
        if ($b) { try { $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); L "clicked $n in $title"; return } catch {} }
    }
}

# 1. Server Manager: installed roles
Start-Process 'C:\Windows\System32\ServerManager.exe' | Out-Null
Start-Sleep 30
Close-Popup 'Server Manager'
Start-Sleep 5
Close-Popup 'Active Directory Domain Services'
Start-Sleep 5
Close-Popup 'Server Manager'
Hold 60 'server manager dashboard'

# 2. ADUC: domain, OU, users
$p = Open-Win 'C:\Windows\System32\dsa.msc' 'Active Directory Users and Computers'
Expand 'Tahani445307276.test'
Expand 'Tahani_445307276_OU'
Select-Node 'Tahani_445307276_OU'
Hold 70 'ou with users'

# 3. Arwa account: Log On To and Logon Hours
$u = Find-El 'Arwa' 'ListItem'
if ($u) {
    try { $u.SetFocus(); Start-Sleep 2 } catch { L 'focus arwa failed' }
    try { $u.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { L 'invoke arwa failed' }
    Start-Sleep 3
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    Start-Sleep 6
    [System.Windows.Forms.SendKeys]::SendWait('^{TAB}')
    Start-Sleep 2
    [System.Windows.Forms.SendKeys]::SendWait('^{TAB}')
    Start-Sleep 3
    Hold 60 'arwa account tab'
    $btn = Find-El 'Logon Hours...' 'Button'
    if ($btn) {
        try { $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 5; Hold 70 'logon hours dialog' } catch { L 'logon hours invoke failed' }
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        Start-Sleep 3
    } else { L 'logon hours button missing' }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Start-Sleep 3
}

# 4. Computers container
Select-Node 'Computers'
Hold 55 'computers container'

# 5. Delegation: show, remove, show again
Start-Process 'cmd.exe' -ArgumentList '/c','dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" & pause' | Out-Null
Hold 50 'dsacls before'
Start-Process 'cmd.exe' -ArgumentList '/c','dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" /R "TAHANI445307276\Mustafa" & timeout 20 & dsacls "OU=Tahani_445307276_OU,DC=Tahani445307276,DC=test" & pause' | Out-Null
Hold 90 'dsacls removal and after'

# 6. Group Policy Management
$p = Open-Win 'C:\Windows\System32\gpmc.msc' 'Group Policy Management'
Expand 'Group Policy Management'
Expand 'Forest: Tahani445307276.test'
Expand 'Domains'
Expand 'Tahani445307276.test'
Select-Node 'Tahani_445307276_OU'
Hold 65 'gpo linked to ou'
Expand 'Group Policy Objects'
Select-Node 'Tahani445307276_GPO'
Hold 55 'gpo selected'
$tab = Find-El 'Settings' 'TabItem'
if ($tab) { try { $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 6 } catch { L 'settings tab failed' } }
Hold 75 'gpo settings'

# 7. DHCP console
$p = Open-Win 'C:\Windows\System32\dhcpmgmt.msc' 'DHCP'
Expand 'dc.tahani445307276.test'
Expand 'IPv4'
Select-Node 'IPv4'
Hold 45 'ipv4 authorized'
$sc = Find-El 'Scope [10.0.0.0] Tahani445307276_Scope' 'TreeItem'
if (-not $sc) { $sc = Find-El 'Tahani445307276_Scope' 'TreeItem' }
if ($sc) {
    try { $sc.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep 4 } catch { L 'scope expand failed' }
    try { $sc.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch { L 'scope select failed' }
}
Hold 55 'scope selected'
$so = Find-El 'Scope Options' 'TreeItem'
if ($so) {
    try { $so.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch { L 'scope options select failed' }
}
Hold 65 'scope options'
$al = Find-El 'Address Leases' 'TreeItem'
if ($al) { try { $al.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 4 } catch {} }
Hold 45 'address leases'

# 8. DNS console
$p = Open-Win 'C:\Windows\System32\dnsmgmt.msc' 'DNS'
Hold 35 'dns console'
L 'showcase done'
Start-Process 'notepad.exe' 'C:\showcase.log' | Out-Null
Hold 90 'showcase log on screen'
Set-Content -Path 'C:\showcase.done' -Value 'done'
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\show.bat" -Force -ErrorAction SilentlyContinue
