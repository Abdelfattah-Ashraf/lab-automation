# lib.ps1 - helpers used by the lab workflow to run work inside the guests and capture real screenshots.
$script:AdminPwd = 'P@ssw0rd2026!'

function Get-GuestSession([string]$vmName, [string]$user) {
    $cred = New-Object System.Management.Automation.PSCredential($user, (ConvertTo-SecureString $script:AdminPwd -AsPlainText -Force))
    for ($i = 0; $i -lt 60; $i++) {
        try { return New-PSSession -VMName $vmName -Credential $cred -ErrorAction Stop } catch { Start-Sleep 15 }
    }
    throw "cannot reach $vmName over PowerShell Direct"
}

# Runs a script block inside the guest as the logged-on interactive user, via a scheduled task,
# so GUI windows really open on the guest desktop. Returns the task's output file content.
function Invoke-InSession([string]$vmName, [string]$user, [string]$scriptPath, [string]$arguments = '', [int]$waitSec = 30) {
    $sess = Get-GuestSession $vmName $user
    try {
        Invoke-Command -Session $sess -ScriptBlock {
            param($p, $a, $u)
            $cmd = "powershell -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$p`" $a"
            schtasks /create /tn labshot /tr $cmd /sc once /st 23:59 /ru $u /rp 'P@ssw0rd2026!' /it /f | Out-Null
            schtasks /run /tn labshot | Out-Null
        } -ArgumentList $scriptPath, $arguments, $user
        Start-Sleep $waitSec
    } finally { Remove-PSSession $sess -ErrorAction SilentlyContinue }
}

function Copy-ToGuest([string]$vmName, [string]$user, [string]$localPath, [string]$guestPath) {
    $sess = Get-GuestSession $vmName $user
    try {
        Invoke-Command -Session $sess -ScriptBlock { param($p) New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null } -ArgumentList $guestPath
        Copy-Item -ToSession $sess -Path $localPath -Destination $guestPath -Force
    } finally { Remove-PSSession $sess -ErrorAction SilentlyContinue }
}

function Copy-FromGuest([string]$vmName, [string]$user, [string]$guestPath, [string]$localPath) {
    $sess = Get-GuestSession $vmName $user
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $localPath) | Out-Null
        Copy-Item -FromSession $sess -Path $guestPath -Destination $localPath -Force
        return (Test-Path $localPath)
    } finally { Remove-PSSession $sess -ErrorAction SilentlyContinue }
}

# Takes one screenshot of the guest desktop and stores it under shots/
function Ensure-Console([string]$vmName) {
    # a VMConnect window keeps an interactive console session alive in the guest, so the
    # windows really render and can be captured
    $script:consoles = @{}
    if (-not $script:consoles.ContainsKey($vmName)) {
        Start-Process vmconnect.exe -ArgumentList 'localhost', $vmName
        Start-Sleep 8
        $script:consoles[$vmName] = $true
    }
}

function Get-Shot([string]$vmName, [string]$user, [string]$scenario, [string]$name, [string]$a1 = '', [string]$a2 = '', [int]$wait = 40, [switch]$marker) {
    Ensure-Console $vmName
    $guestPng = "C:\lab\shots\$name.png"
    $args = "-Scenario $scenario -Out `"$guestPng`""
    if ($a1) { $args += " -Arg1 `"$a1`"" }
    if ($a2) { $args += " -Arg2 `"$a2`"" }
    if ($marker) { $args += " -Marker" }
    Invoke-InSession $vmName $user 'C:\lab\capture.ps1' $args $wait
    $local = "C:\lab\shots\$name.png"
    $ok = Copy-FromGuest $vmName $user $guestPng $local
    if ($ok) { Write-Host "shot $name : $((Get-Item $local).Length) bytes" } else { Write-Host "shot $name : MISSING" }
}

# --- window-targeted capture: prints the window itself, so an occluding console cannot ruin the shot
function Save-WindowShot {
    param([System.Diagnostics.Process]$Proc, [string]$Path)
    if (-not $Proc) { throw "Save-WindowShot: no process" }
    Add-Type -AssemblyName System.Drawing
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
public struct RECT { public int Left, Top, Right, Bottom; }
'@
    if (-not ('LabWin2' -as [type])) { Add-Type -MemberDefinition $sig -Name LabWin2 -Namespace Lab -PassThru | Out-Null }
    $h = $Proc.MainWindowHandle
    [Lab.LabWin2]::ShowWindow($h, 3) | Out-Null
    [Lab.LabWin2]::SetForegroundWindow($h) | Out-Null
    Start-Sleep 2
    $r = New-Object Lab.LabWin2+RECT
    [Lab.LabWin2]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
    if ($w -le 0 -or $ht -le 0) { throw "bad window rect" }
    $bmp = New-Object System.Drawing.Bitmap $w, $ht
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [Lab.LabWin2]::PrintWindow($h, $hdc, 2) | Out-Null   # 2 = PW_RENDERFULLCONTENT
    $g.ReleaseHdc($hdc); $g.Dispose()
    New-Item -ItemType Directory -Force -Path (Split-Path $Path) | Out-Null
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}

# --- click an element by name/type anywhere on the desktop
function Click-Named {
    param([string]$Name, [string]$Type = 'TreeItem', [int]$Wait = 3)
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, $Name)),
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::$Type)))
    $el = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
    if (-not $el) { return $false }
    try {
        $sel = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        $sel.Select()
    } catch {
        try { $inv = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern); $inv.Invoke() } catch { try { $el.SetFocus() } catch {} }
    }
    Start-Sleep $Wait
    return $true
}

function Get-WindowByTitle {
    param([string]$TitleLike)
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Window)
    $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
    foreach ($w in $wins) { if ($w.Current.Name -like "*$TitleLike*") { return $w } }
    return $null
}

function Save-WindowShotTitle {
    param([string]$TitleLike, [string]$Path, [int]$TimeoutSec = 30)
    Add-Type -AssemblyName System.Drawing
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
public struct RECT { public int Left, Top, Right, Bottom; }
'@
    if (-not ('LabWin3' -as [type])) { Add-Type -MemberDefinition $sig -Name LabWin3 -Namespace Lab -PassThru | Out-Null }
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $el = $null
    while ((Get-Date) -lt $deadline) {
        $el = Get-WindowByTitle $TitleLike
        if ($el) { break }
        Start-Sleep 1
    }
    if (-not $el) { throw "window '$TitleLike' not found" }
    Start-Sleep 2
    $h = [IntPtr]$el.Current.NativeWindowHandle
    $r = New-Object Lab.LabWin3+RECT
    [Lab.LabWin3]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
    if ($w -le 0 -or $ht -le 0) { throw "bad rect for $TitleLike" }
    $bmp = New-Object System.Drawing.Bitmap $w, $ht
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [Lab.LabWin3]::PrintWindow($h, $hdc, 2) | Out-Null
    $g.ReleaseHdc($hdc); $g.Dispose()
    New-Item -ItemType Directory -Force -Path (Split-Path $Path) | Out-Null
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Write-Host "window shot $Path ($w x $ht)"
}

# Switch PC1's auto-logon to a domain user so that user-level policies really apply in the
# captured session, then wait for the reboot to finish.
function Set-ClientAutoLogon {
    param([string]$User, [string]$Netbios, [string]$Password)
    $s = Get-GuestSession 'PC1' 'LabUser'
    Invoke-Command -Session $s -ScriptBlock {
        param($u, $d, $p)
        try { Add-LocalGroupMember -Group 'Administrators' -Member "$d\$u" -ErrorAction SilentlyContinue } catch { }
        $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
        Set-ItemProperty $k DefaultUserName   $u
        Set-ItemProperty $k DefaultDomainName $d
        Set-ItemProperty $k DefaultPassword   $p
        Set-ItemProperty $k AutoAdminLogon    '1'
        Set-ItemProperty $k AutoLogonCount    999
        shutdown /r /t 0
    } -ArgumentList $User, $Netbios, $Password
    Remove-PSSession $s -ErrorAction SilentlyContinue
    Start-Sleep 150
    Write-Host "client auto-logon switched to $Netbios\$User"
}

function Find-Element($root, [string]$name, [string]$type) {
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, $name)),
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::$type)))
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
}

function Invoke-Button($el) {
    if (-not $el) { return }
    try { $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
    catch { try { $el.SetFocus(); [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') } catch {} }
}

function Mouse-Click-Element($el) {
    if (-not $el) { return $false }
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, int dwExtraInfo);
'@
    if (-not ('LabMouse' -as [type])) { Add-Type -MemberDefinition $sig -Name LabMouse -Namespace Lab -PassThru | Out-Null }
    $r = $el.Current.BoundingRectangle
    if ($r.Width -le 0) { return $false }
    [Lab.LabMouse]::SetCursorPos([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)) | Out-Null
    Start-Sleep -Milliseconds 400
    [Lab.LabMouse]::mouse_event(0x0002, 0, 0, 0, 0)
    Start-Sleep -Milliseconds 120
    [Lab.LabMouse]::mouse_event(0x0004, 0, 0, 0, 0)
    Start-Sleep 2
    return $true
}

function Find-InWindow($window, [string]$name, [string]$type) {
    if (-not $window) { return $null }
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, $name)),
        (New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::$type)))
    return $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
}
