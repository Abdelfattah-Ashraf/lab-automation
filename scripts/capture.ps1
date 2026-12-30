# capture.ps1 - runs INSIDE the guest, in the interactive session, and saves real screenshots.
# Usage: powershell -ExecutionPolicy Bypass -File C:\lab\capture.ps1 -Scenario <name> -Out <png path>
param(
    [Parameter(Mandatory)] [string] $Scenario,
    [Parameter(Mandatory)] [string] $Out,
    [string] $Arg1 = '',
    [string] $Arg2 = '',
    [switch] $Marker
)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes


function Open-Marker {
    $txt = @"
462CIS-3  Networks Administration
Lab#6 - Practical Assignment Group 2
Instructor: Dr. Arwa Mohamed Eldhai
Student: Tahani
University ID: 445307276
Evidence marker: NA-Tahani-445307276-Code
"@
    $f = 'C:\lab\marker.txt'
    Set-Content -Path $f -Value $txt -Encoding UTF8
    Start-Process notepad.exe -ArgumentList $f
    Start-Sleep 4
    $p = Get-Process notepad -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { return }
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int X, int Y, int cx, int cy, uint flags);
'@
    if (-not ('MarkerWin' -as [type])) { Add-Type -MemberDefinition $sig -Name MarkerWin -Namespace Lab -PassThru | Out-Null }
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $w = 430; $h = 300
    $x = $vs.Right - $w; $y = $vs.Top
    [Lab.MarkerWin]::SetWindowPos($p.MainWindowHandle, [IntPtr](-1), $x, $y, $w, $h, 0x0040) | Out-Null
    Start-Sleep 2
}

function Save-Screen([string]$path) {
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($bounds.X, $bounds.Y, 0, 0, $bmp.Size)
    New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}

function Wait-Window([string]$titlePart, [int]$timeoutSec = 60) {
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    while ((Get-Date) -lt $deadline) {
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1
        if ($p) { Start-Sleep 2; return $p }
        Start-Sleep 1
    }
    return $null
}

function Focus-Window($proc) {
    if (-not $proc) { return }
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
    $t = Add-Type -MemberDefinition $sig -Name Win -Namespace Lab -PassThru
    $t::ShowWindow($proc.MainWindowHandle, 3) | Out-Null   # maximize
    $t::SetForegroundWindow($proc.MainWindowHandle) | Out-Null
    Start-Sleep 2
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

function Expand-Node($window, [string]$name) {
    $el = Find-Element $window $name 'TreeItem'
    if ($el) {
        $pattern = $el.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
        try { $pattern.Expand() } catch { }
        Start-Sleep 1
        try { $el.SetFocus() } catch { }
        Start-Sleep 1
        return $true
    }
    return $false
}


function Get-Window([string]$titlePart) {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::NameProperty, $titlePart)
    $w = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
    if ($w) { return $w }
    $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
        [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($c in $all) { if ($c.Current.Name -like "*$titlePart*") { return $c } }
    return $null
}

function Select-Tab($win, [string]$name) {
    $tab = Find-Element $win $name 'TabItem'
    if ($tab) {
        $pat = $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        try { $pat.Select(); Start-Sleep 2; return $true } catch { return $false }
    }
    return $false
}

function Add-Counter($dlg, [string]$section, [string]$counter) {
    $sec = Find-Element $dlg $section 'TreeItem'
    if (-not $sec) { return $false }
    $pat = $sec.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    try { $pat.Expand() } catch { }
    Start-Sleep 1
    $c = Find-Element $dlg $counter 'TreeItem'
    if (-not $c) { return $false }
    $sel = $c.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
    try { $sel.Select() } catch { }
    Start-Sleep 1
    $add = Find-Element $dlg 'Add >>' 'Button'
    if (-not $add) { $add = Find-Element $dlg 'Add' 'Button' }
    if (-not $add) { return $false }
    try { $add.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { return $false }
    Start-Sleep 1
    return $true
}


function Click-At([int]$x, [int]$y) {
    $sig = @'
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint cButtons, int dwExtraInfo);
'@
    $m = Add-Type -MemberDefinition $sig -Name Mouse -Namespace Lab -PassThru
    $m::SetCursorPos($x, $y) | Out-Null
    Start-Sleep -Milliseconds 300
    $m::mouse_event(0x0002, 0, 0, 0, 0)
    Start-Sleep -Milliseconds 120
    $m::mouse_event(0x0004, 0, 0, 0, 0)
    Start-Sleep -Milliseconds 400
}

function Open-Console([string]$exe, [string]$titlePart, [int]$wait = 60) {
    Start-Process $exe | Out-Null
    $p = Wait-Window $titlePart $wait
    Focus-Window $p
    return $p
}



function Open-FolderProperties([string]$path) {
    $shell = New-Object -ComObject Shell.Application
    $parent = Split-Path $path -Parent
    $leaf = Split-Path $path -Leaf
    $folder = $shell.Namespace($parent)
    $item = $folder.ParseName($leaf)
    $item.InvokeVerb('properties')
    Start-Sleep 4
}

function Invoke-Button($el) {
    $pat = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $pat.Invoke()
}

function Select-Tab([string]$name) {
    $el = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) $name 'TabItem'
    if ($el) {
        $sel = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        $sel.Select()
        Start-Sleep 2
        return $true
    }
    return $false
}

function Select-Object-InAd([string]$name) {
    # type the name into the ADUC list view search and open the first match
    Start-Sleep 3
    [System.Windows.Forms.SendKeys]::SendWait("{TAB}")
    Start-Sleep 1
    $el = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) $name 'ListItem'
    if ($el) {
        try { $el.SetFocus() } catch { }
        Start-Sleep 1
        return $true
    }
    return $false
}

function Send-Object-Properties {
    [System.Windows.Forms.SendKeys]::SendWait("%{ENTER}")
    Start-Sleep 4
}

function Hide-Others {
    try { (New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep 2 } catch { }
}
Hide-Others
if ($Marker) { Open-Marker }


Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WinRect {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    public static int[] Get(IntPtr h) {
        RECT r; if (!GetWindowRect(h, out r)) return null;
        return new int[] { r.Left, r.Top, r.Right, r.Bottom };
    }
}
"@ -ErrorAction SilentlyContinue

function Save-WindowProc([string]$path, $proc) {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $done = $false
    if ($proc -and -not $proc.HasExited) {
        $a = [WinRect]::Get($proc.MainWindowHandle)
        if ($a) {
            $x = [Math]::Max(0, $a[0] - $b.X); $y = [Math]::Max(0, $a[1] - $b.Y)
            $w = [Math]::Min($b.Width - $x, $a[2] - $a[0]); $h = [Math]::Min($b.Height - $y, $a[3] - $a[1])
            if ($w -gt 200 -and $h -gt 150) {
                $crop = New-Object System.Drawing.Bitmap $w, $h
                $g2 = [System.Drawing.Graphics]::FromImage($crop)
                $g2.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0,0,$w,$h), (New-Object System.Drawing.Rectangle $x,$y,$w,$h), [System.Drawing.GraphicsUnit]::Pixel)
                New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
                $crop.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $g2.Dispose(); $crop.Dispose(); $done = $true
            }
        }
    }
    $g.Dispose(); $bmp.Dispose()
    if (-not $done) { throw "no window to crop for $path" }
}

function Save-Window([string]$path, [string]$titlePart) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($bounds.X, $bounds.Y, 0, 0, $bmp.Size)
    $done = $false
    if ($p) {
        $a = [WinRect]::Get($p.MainWindowHandle)
        if ($a) {
            $x = [Math]::Max(0, $a[0] - $bounds.X)
            $y = [Math]::Max(0, $a[1] - $bounds.Y)
            $w = [Math]::Min($bounds.Width - $x, $a[2] - $a[0])
            $h = [Math]::Min($bounds.Height - $y, $a[3] - $a[1])
            if ($w -gt 200 -and $h -gt 150) {
                $crop = New-Object System.Drawing.Bitmap $w, $h
                $g2 = [System.Drawing.Graphics]::FromImage($crop)
                $g2.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0, 0, $w, $h),
                              (New-Object System.Drawing.Rectangle $x, $y, $w, $h),
                              [System.Drawing.GraphicsUnit]::Pixel)
                New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
                $crop.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
                $g2.Dispose(); $crop.Dispose(); $done = $true
            }
        }
    }
    $g.Dispose(); $bmp.Dispose()
    if (-not $done) { Save-Screen $path }
}

switch ($Scenario) {

    # ---------------- Lab 2 / 3 / 4 / 5 / 6: AD consoles on the DC ----------------
    'servermanager' {
        Start-Process 'C:\Windows\system32\ServerManager.exe' | Out-Null
        $p = Wait-Window 'Server Manager' 90
        Focus-Window $p
        Start-Sleep 8
        Save-Screen $Out
    }
    'aduc-ou' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg1 | Out-Null
        Start-Sleep 2
        Save-Screen $Out
    }
    'aduc-computers' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg1 | Out-Null
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) 'Computers' | Out-Null
        Start-Sleep 2
        Save-Screen $Out
    }
    'gpmc' {
        $p = Open-Console 'gpmc.msc' 'Group Policy Management' 120
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg1 | Out-Null
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg2 | Out-Null
        Start-Sleep 3
        Save-Screen $Out
    }
    'share-advanced' {
        Start-Process explorer.exe "C:\" | Out-Null
        Start-Sleep 5
        Save-Screen $Out
    }
    'dhcp' {
        $p = Open-Console 'dhcpmgmt.msc' 'DHCP' 120
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg1 | Out-Null
        Start-Sleep 2
        Save-Screen $Out
    }
    'wbadmin' {
        Start-Process 'C:\Windows\system32\wbadmin.msc' | Out-Null
        $p = Wait-Window 'Windows Server Backup' 120
        Focus-Window $p
        Start-Sleep 5
        Save-Screen $Out
    }
    'taskmgr' {
        Start-Process taskmgr.exe | Out-Null
        $p = Wait-Window 'Task Manager' 60
        Focus-Window $p
        Start-Sleep 4
        # open the full view and the Performance tab so the graphs are visible
        $md = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'More details' 'Button'
        if ($md) { Invoke-Button $md; Start-Sleep 5 }
        if (-not (Select-Tab 'Performance')) {
            $pt = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Performance' 'TabItem'
            if ($pt) { try { $pt.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {} }
        }
        Start-Sleep 6
        Save-Screen $Out
    }
    'perfmon' {
        Start-Process perfmon.exe | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 8
        Save-Screen $Out
    }
    'eventvwr' {
        Start-Process eventvwr.exe | Out-Null
        $p = Wait-Window 'Event Viewer' 90
        Focus-Window $p
        Start-Sleep 12
        # open Windows Logs > System so a real event list with details is on screen
        $root = [System.Windows.Automation.AutomationElement]::RootElement
        foreach ($n in 'Windows Logs','System') {
            $node = Find-Element $root $n 'TreeItem'
            if ($node) {
                try { $node.SetFocus(); [System.Windows.Forms.SendKeys]::SendWait('{RIGHT}'); Start-Sleep 1; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') } catch {}
                Start-Sleep 4
            }
        }
        Start-Sleep 6
        Save-Screen $Out
    }

    'taskmgr-perf' {
        Start-Process taskmgr.exe | Out-Null
        $p = Wait-Window 'Task Manager' 60
        Focus-Window $p
        Start-Sleep 5
        $win = Get-Window 'Task Manager'
        if ($win) { Select-Tab $win 'Performance' | Out-Null }
        Start-Sleep 8
        Save-Screen $Out
    }
    'resmon-disk' {
        Start-Process 'C:\Windows\System32\resmon.exe' | Out-Null
        $p = Wait-Window 'Resource Monitor' 60
        Focus-Window $p
        Start-Sleep 5
        $win = Get-Window 'Resource Monitor'
        if ($win) { Select-Tab $win 'Disk' | Out-Null }
        Start-Sleep 8
        Save-Screen $Out
    }
    'perfmon-counters' {
        Start-Process 'C:\Windows\System32\perfmon.exe' | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 10
        $win = Get-Window 'Performance Monitor'
        if ($win) {
            $node = Find-Element $win 'Performance Monitor' 'TreeItem'
            if ($node) { try { $node.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {} }
            Start-Sleep 3
            [System.Windows.Forms.SendKeys]::SendWait("^i")
            Start-Sleep 6
        }
        $dlg = Get-Window 'Add Counters'
        if ($dlg) {
            Add-Counter $dlg 'Processor' '% Processor Time' | Out-Null
            Add-Counter $dlg 'LogicalDisk' '% Disk Time' | Out-Null
            Add-Counter $dlg 'PhysicalDisk' 'Disk Bytes/sec' | Out-Null
            $ok = Find-Element $dlg 'OK' 'Button'
            if (-not $ok) { $ok = Find-Element $dlg 'Ok' 'Button' }
            if ($ok) { try { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
            Start-Sleep 3
            Focus-Window $p
        }
        Start-Sleep 25
        Save-Screen $Out
    }
    'eventvwr-system' {
        Start-Process eventvwr.exe | Out-Null
        $p = Wait-Window 'Event Viewer' 90
        Focus-Window $p
        Start-Sleep 10
        $win = Get-Window 'Event Viewer'
        if ($win) {
            Expand-Node $win 'Windows Logs' | Out-Null
            Start-Sleep 2
            $sys = Find-Element $win 'System' 'TreeItem'
            if ($sys) {
                try { $sys.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {}
                Start-Sleep 8
            }
            $item = $null
            foreach ($nm in @('Event list','Event list pane','')) {
                if ($nm) { $list = Find-Element $win $nm 'List' } else { $list = $null }
                if (-not $list) {
                    $list = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
                        (New-Object System.Windows.Automation.PropertyCondition(
                            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                            [System.Windows.Automation.ControlType]::DataGrid)))
                }
                if ($list) {
                    $item = $list.FindFirst([System.Windows.Automation.TreeScope]::Children,
                        (New-Object System.Windows.Automation.PropertyCondition(
                            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                            [System.Windows.Automation.ControlType]::DataItem)))
                    if ($item) { break }
                }
            }
            if ($item) {
                try { $item.SetFocus() } catch {}
                Start-Sleep 1
                [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
                Start-Sleep 5
            }
        }
        Save-Screen $Out
    }

    'taskmgr-perf2' {
        Start-Process taskmgr.exe | Out-Null
        $p = Wait-Window 'Task Manager' 60
        Focus-Window $p
        Start-Sleep 5
        # compact view has no tabs: click "More details", then the Performance tab
        Click-At 65 704
        Start-Sleep 4
        Click-At 170 321
        Start-Sleep 8
        Save-Screen $Out
    }
    'resmon-disk2' {
        Start-Process 'C:\Windows\System32\resmon.exe' | Out-Null
        $p = Wait-Window 'Resource Monitor' 60
        Focus-Window $p
        Start-Sleep 6
        Click-At 254 57
        Start-Sleep 8
        Save-Screen $Out
    }
    'perfmon-counters2' {
        Start-Process 'C:\Windows\System32\perfmon.exe' | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 10
        [System.Windows.Forms.SendKeys]::SendWait("^i")
        Start-Sleep 6
        $dlg = Get-Window 'Add Counters'
        if ($dlg) {
            foreach ($c in @('\Processor(_Total)\% Processor Time','\LogicalDisk(_Total)\% Disk Time','\PhysicalDisk(_Total)\Disk Bytes/sec')) {
                $edit = $dlg.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
                    (New-Object System.Windows.Automation.PropertyCondition(
                        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                        [System.Windows.Automation.ControlType]::Edit)))
                if ($edit) {
                    try { $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($c) } catch {}
                    Start-Sleep 1
                }
                $search = Find-Element $dlg 'Search' 'Button'
                if ($search) { try { $search.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
                Start-Sleep 3
                Click-At 300 240
                Start-Sleep 1
                Click-At 458 559
                Start-Sleep 2
            }
            $ok = Find-Element $dlg 'OK' 'Button'
            if ($ok) { try { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
            Start-Sleep 4
            Focus-Window $p
        }
        Start-Sleep 25
        Save-Screen $Out
    }

    'taskmgr-perf3' {
        Start-Process taskmgr.exe | Out-Null
        $p = Wait-Window 'Task Manager' 60
        Start-Sleep 5
        $win = Get-Window 'Task Manager'
        $more = Find-Element $win 'More details' 'Button'
        if ($more) { try { $more.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {}; Start-Sleep 4 }
        $tab = Find-Element $win 'Performance' 'TabItem'
        if ($tab) { try { $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {}; Start-Sleep 3 }
        $t2 = Find-Element (Get-Window 'Task Manager') 'Performance' 'TabItem'
        if ($t2) { try { $t2.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {} }
        Click-At 110 57
        Start-Sleep 10
        Save-Screen $Out
    }
    'perfmon-counters3' {
        Start-Process 'C:\Windows\System32\perfmon.exe' | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 10
        [System.Windows.Forms.SendKeys]::SendWait("^i")
        Start-Sleep 6
        $dlg = Get-Window 'Add Counters'
        if ($dlg) {
            foreach ($pair in @(@('Processor','% Processor Time'), @('LogicalDisk','% Disk Time'), @('PhysicalDisk','Disk Bytes/sec'))) {
                $obj = Find-Element $dlg $pair[0] 'TreeItem'
                if ($obj) {
                    try { $obj.SetFocus() } catch {}
                    Start-Sleep 1
                    [System.Windows.Forms.SendKeys]::SendWait("{RIGHT}")
                    Start-Sleep 2
                }
                $cnt = Find-Element (Get-Window 'Add Counters') $pair[1] 'TreeItem'
                if ($cnt) {
                    try { $cnt.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() } catch {}
                    Start-Sleep 1
                }
                $add = Find-Element (Get-Window 'Add Counters') 'Add >>' 'Button'
                if ($add) { try { $add.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
                Start-Sleep 2
            }
            $ok = Find-Element (Get-Window 'Add Counters') 'OK' 'Button'
            if ($ok) { try { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {} }
            Start-Sleep 4
            Focus-Window $p
        }
        Start-Sleep 25
        Save-Screen $Out
    }
    'winver' {
        Start-Process 'C:\Windows\System32\winver.exe' | Out-Null
        $p = Wait-Window 'About Windows' 60
        Focus-Window $p
        Start-Sleep 4
        Save-Screen $Out
    }

    'servermanager2' {
        Start-Process 'C:\Windows\system32\ServerManager.exe' | Out-Null
        $p = Wait-Window 'Server Manager' 90
        Focus-Window $p
        Start-Sleep 10
        # dismiss the Azure Arc / Windows Admin Center notification so the dashboard is clear
        Click-At 612 143
        Start-Sleep 3
        Save-Window $Out 'Server Manager'
    }
    'ps-command2' {
        Start-Process powershell -ArgumentList '-NoExit','-Command',$Arg1 | Out-Null
        $p = Wait-Window 'Windows PowerShell' 60
        Focus-Window $p
        Start-Sleep 10
        Save-Window $Out 'Windows PowerShell'
    }
    'perfmon-counters4' {
        Start-Process 'C:\Windows\System32\perfmon.exe' | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 10
        [System.Windows.Forms.SendKeys]::SendWait("^i")
        Start-Sleep 6
        foreach ($c in @('{%} Processor Time','{%} Disk Time','Disk Bytes/sec')) {
            Click-At 300 522
            Start-Sleep 1
            [System.Windows.Forms.SendKeys]::SendWait("^a")
            Start-Sleep 1
            [System.Windows.Forms.SendKeys]::SendWait($c)
            Start-Sleep 2
            Click-At 456 522
            Start-Sleep 3
            Click-At 300 240
            Start-Sleep 1
            Click-At 458 559
            Start-Sleep 3
        }
        Click-At 734 601
        Start-Sleep 5
        Focus-Window $p
        Start-Sleep 25
        Save-Screen $Out
    }
    'perfmon-counters5' {
        Start-Process 'C:\Windows\System32\perfmon.exe' | Out-Null
        $p = Wait-Window 'Performance Monitor' 90
        Focus-Window $p
        Start-Sleep 10
        [System.Windows.Forms.SendKeys]::SendWait("^i")
        Start-Sleep 6
        $paths = @('\\Processor{(}_Total{)}\\% Processor Time',
                   '\\LogicalDisk{(}_Total{)}\\% Disk Time',
                   '\\PhysicalDisk{(}_Total{)}\\Disk Bytes/sec')
        foreach ($c in $paths) {
            Click-At 300 522
            Start-Sleep 1
            [System.Windows.Forms.SendKeys]::SendWait("^a")
            Start-Sleep 1
            [System.Windows.Forms.SendKeys]::SendWait($c)
            Start-Sleep 2
            Click-At 456 522
            Start-Sleep 3
            Click-At 300 240
            Start-Sleep 1
            Click-At 458 559
            Start-Sleep 3
            Click-At 669 416   # dismiss the "already selected" message if it appeared
            Start-Sleep 2
        }
        Click-At 734 601
        Start-Sleep 6
        Focus-Window $p
        Start-Sleep 25
        Save-Screen $Out
    }

    'wbconsole2' {
        Start-Process 'C:\Windows\system32\wbadmin.msc' | Out-Null
        $p = Wait-Window 'Windows Server Backup' 120
        Focus-Window $p
        Start-Sleep 8
        Save-Window $Out 'Windows Server Backup'
    }
    'explorer-path2' {
        Start-Process explorer.exe $Arg1 | Out-Null
        Start-Sleep 8
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$Arg1*" } | Select-Object -First 1
        if ($p) { Focus-Window $p; Start-Sleep 2 }
        Save-Window $Out 'Information_Systems_Department'
    }
    'notepad-report2' {
        Start-Process notepad.exe 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' | Out-Null
        $p = Wait-Window 'Monthly_Report' 60
        Focus-Window $p
        Start-Sleep 5
        Save-Window $Out 'Monthly_Report'
    }
    'cmd-command2' {
        Start-Process cmd.exe -ArgumentList "/k $Arg1" | Out-Null
        $p = Wait-Window 'Command Prompt' 60
        Focus-Window $p
        $wait = 10
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-Window $Out 'Command Prompt'
    }
    'ps-command3' {
        Start-Process powershell -ArgumentList '-NoExit','-Command',$Arg1 | Out-Null
        $p = Wait-Window 'Windows PowerShell' 60
        Focus-Window $p
        $wait = 12
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-Window $Out 'Windows PowerShell'
    }

    'cmd-crop' {
        $proc = Start-Process cmd.exe -ArgumentList "/k cd /d C:\ && $Arg1" -WorkingDirectory 'C:\' -PassThru
        Start-Sleep 6
        $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
        if ($p) { Focus-Window $p }
        $wait = 12
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-WindowProc $Out (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)
    }
    'ps-crop' {
        $proc = Start-Process powershell -ArgumentList '-NoExit','-Command',("cd C:\; " + $Arg1) -WorkingDirectory 'C:\' -PassThru
        Start-Sleep 6
        $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
        if ($p) { Focus-Window $p }
        $wait = 14
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-WindowProc $Out (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)
    }

    'explorer-crop' {
        $proc = Start-Process explorer.exe -ArgumentList $Arg1 -PassThru
        Start-Sleep 8
        # explorer hands the window to an existing process; find it by the path in the title
        $p = Get-Process | Where-Object { $_.MainWindowTitle -like '*Reports*' } | Select-Object -First 1
        if (-not $p) { $p = Get-Process explorer | Where-Object { $_.MainWindowTitle } | Select-Object -First 1 }
        if ($p) { Focus-Window $p; Start-Sleep 3; Save-WindowProc $Out $p } else { throw 'no explorer window' }
    }
    'notepad-crop' {
        $proc = Start-Process notepad.exe -ArgumentList 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' -PassThru
        Start-Sleep 8
        Focus-Window $proc
        Start-Sleep 4
        Save-WindowProc $Out $proc
    }
    'explorer-path' {
        Start-Process explorer.exe $Arg1 | Out-Null
        Start-Sleep 6
        Save-Screen $Out
    }
    'cmd-command' {
        # opens an elevated command prompt and runs the given command, then screenshots it
        Start-Process cmd.exe -ArgumentList "/k $Arg1" | Out-Null
        $p = Wait-Window 'Command Prompt' 60
        Focus-Window $p
        $wait = 6
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-Screen $Out
    }

    'wbconsole' {
        Start-Process 'C:\Windows\system32\wbadmin.msc' | Out-Null
        $p = Wait-Window 'Windows Server Backup' 90
        Focus-Window $p
        Start-Sleep 6
        Save-Screen $Out
    }
    'ps-command' {
        Start-Process powershell -ArgumentList '-NoExit','-Command',$Arg1 | Out-Null
        $p = Wait-Window 'Windows PowerShell' 60
        Focus-Window $p
        $wait = 8
        if ($Arg2) { $wait = [int]$Arg2 }
        Start-Sleep $wait
        Save-Screen $Out
    }

    # ---------------- AD object dialogs (UI Automation) ----------------
    'logon-hours' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Select-Object-InAd $Arg1
        Send-Object-Properties
        $acct = Select-Tab 'Account'
        $btn = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Logon Hours...' 'Button'
        if ($btn) { (Invoke-Button $btn) ; Start-Sleep 3 }
        Save-Screen $Out
    }
    'logon-workstations' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Select-Object-InAd $Arg1
        Send-Object-Properties
        Select-Tab 'Account' | Out-Null
        $btn = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Log On To...' 'Button'
        if ($btn) { Invoke-Button $btn; Start-Sleep 3 }
        Save-Screen $Out
    }
    'group-members' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Select-Object-InAd $Arg1
        Send-Object-Properties
        Select-Tab 'Members' | Out-Null
        Start-Sleep 2
        Save-Screen $Out
    }
    'ou-security' {
        $p = Open-Console 'dsa.msc' 'Active Directory Users and Computers' 90
        Select-Object-InAd $Arg1
        Send-Object-Properties
        Select-Tab 'Security' | Out-Null
        Start-Sleep 1
        $btn = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Advanced' 'Button'
        if ($btn) { Invoke-Button $btn; Start-Sleep 4 }
        Save-Screen $Out
    }
    'controlpanel' {
        Start-Process control.exe | Out-Null
        Start-Sleep 6
        Save-Screen $Out
    }
    'resmon' {
        Start-Process resmon.exe | Out-Null
        $p = Wait-Window 'Resource Monitor' 60
        Focus-Window $p
        $tab = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Disk' 'TabItem'
        if ($tab) { (Invoke-Button $tab); Start-Sleep 2 }
        Start-Sleep 3
        Save-Screen $Out
    }
    'feature-check' {
        Start-Process powershell.exe -ArgumentList "-NoExit -Command `"Get-WindowsFeature Windows-Server-Backup,DHCP,AD-Domain-Services,DNS | Format-Table Name,InstallState -AutoSize`"" | Out-Null
        $p = Wait-Window 'Windows PowerShell' 60
        Focus-Window $p
        Start-Sleep 10
        Save-Screen $Out
    }

    # ---------------- folder property dialogs ----------------
    'share-advanced' {
        Open-FolderProperties $Arg1
        Select-Tab 'Sharing' | Out-Null
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Advanced Sharing...' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 3 }
        Save-Screen $Out
    }
    'share-permissions' {
        Open-FolderProperties $Arg1
        Select-Tab 'Sharing' | Out-Null
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Advanced Sharing...' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 3 }
        $p = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Permissions' 'Button'
        if ($p) { Invoke-Button $p; Start-Sleep 3 }
        Save-Screen $Out
    }
    'ntfs-advanced' {
        Open-FolderProperties $Arg1
        Select-Tab 'Security' | Out-Null
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Advanced' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 4 }
        Save-Screen $Out
    }
    'dhcp-options' {
        $p = Open-Console 'dhcpmgmt.msc' 'DHCP' 120
        Expand-Node ([System.Windows.Automation.AutomationElement]::RootElement) $Arg1 | Out-Null
        Start-Sleep 1
        $sc = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Scope Options' 'TreeItem'
        if ($sc) { try { $sc.SetFocus() } catch { }; Start-Sleep 2 }
        Save-Screen $Out
    }
    'backup-once' {
        $p = Open-Console 'C:\Windows\system32\wbadmin.msc' 'Windows Server Backup' 120
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Backup Once...' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 4 }
        Save-Screen $Out
    }
    'notepad-report' {
        Start-Process notepad.exe 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' | Out-Null
        Start-Sleep 5
        Save-Screen $Out
    }

    # ---------------- Lab 8: walk the Windows Server Backup wizards and save each page ----------------
    'wb-backup-run' {
        $dir = Split-Path $Out -Parent
        $p = Open-Console 'C:\Windows\system32\wbadmin.msc' 'Windows Server Backup' 120
        Start-Sleep 3
        Save-Screen (Join-Path $dir 'lab8_a.png')            # console
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Backup Once...' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 5 }
        Save-Screen (Join-Path $dir 'lab8_b.png')            # backup options
        [System.Windows.Forms.SendKeys]::SendWait('%N')      # Next
        Start-Sleep 4
        Save-Screen (Join-Path $dir 'lab8_c.png')            # select backup configuration
        $r = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Custom' 'RadioButton'
        if ($r) { $sel = $r.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern); $sel.Select(); Start-Sleep 2 }
        [System.Windows.Forms.SendKeys]::SendWait('%N')
        Start-Sleep 5
        Save-Screen (Join-Path $dir 'lab8_d.png')            # select items
        $add = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Add Items' 'Button'
        if ($add) { Invoke-Button $add; Start-Sleep 4 }
        Save-Screen (Join-Path $dir 'lab8_e.png')            # add items dialog
    }
    'wb-backup-finish' {
        $dir = Split-Path $Out -Parent
        # the Add Items dialog is open: tick the departmental folder, confirm, then walk to the end
        $tree = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Local Disk (C:)' 'TreeItem'
        if ($tree) { try { $tree.SetFocus() } catch {}; [System.Windows.Forms.SendKeys]::SendWait('{RIGHT}'); Start-Sleep 1 }
        $item = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Information_Systems_Department' 'TreeItem'
        if ($item) { try { $item.SetFocus() } catch {}; [System.Windows.Forms.SendKeys]::SendWait(' '); Start-Sleep 1 }
        Save-Screen (Join-Path $dir 'lab8_f.png')            # folder ticked
        [System.Windows.Forms.SendKeys]::SendWait('%O')      # OK
        Start-Sleep 3
        [System.Windows.Forms.SendKeys]::SendWait('%N')      # Next -> destination
        Start-Sleep 4
        Save-Screen (Join-Path $dir 'lab8_g.png')            # destination page
        [System.Windows.Forms.SendKeys]::SendWait('%N')      # Next -> advanced/summary
        Start-Sleep 3
        [System.Windows.Forms.SendKeys]::SendWait('%N')
        Start-Sleep 3
        Save-Screen (Join-Path $dir 'lab8_h.png')            # confirmation
        [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') # start the backup
        Start-Sleep 90
        Save-Screen (Join-Path $dir 'lab8_i.png')            # progress / completed
    }
    'wb-recover-run' {
        $dir = Split-Path $Out -Parent
        $p = Open-Console 'C:\Windows\system32\wbadmin.msc' 'Windows Server Backup' 120
        Start-Sleep 3
        $b = Find-Element ([System.Windows.Automation.AutomationElement]::RootElement) 'Recover...' 'Button'
        if ($b) { Invoke-Button $b; Start-Sleep 5 }
        Save-Screen (Join-Path $dir 'lab8_j.png')            # recovery wizard first page
        [System.Windows.Forms.SendKeys]::SendWait('%N')
        Start-Sleep 5
        Save-Screen (Join-Path $dir 'lab8_k.png')            # select backup date
    }

    # ---------------- Lab 1: Hyper-V Manager GUI, VM settings pages ----------------
    'hyperv-gui' {
        $dir = Split-Path $Out -Parent
        $vmName = $Arg1
        $p = Open-Console 'C:\Windows\System32\virtmgmt.msc' 'Hyper-V Manager' 150
        Start-Sleep 6
        $root = [System.Windows.Automation.AutomationElement]::RootElement
        # expand the host node in the left tree
        $hostNode = Find-Element $root $env:COMPUTERNAME 'TreeItem'
        if ($hostNode) {
            try {
                $ec = $hostNode.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
                $ec.Expand()
            } catch { }
            Start-Sleep 3
        }
        Save-Screen (Join-Path $dir 'hv_1.png')      # Hyper-V Manager with the VM list
        # select the VM in the list
        $vmItem = Find-Element $root $vmName 'ListItem'
        if (-not $vmItem) { $vmItem = Find-Element $root $vmName 'DataItem' }
        if ($vmItem) { try { $vmItem.SetFocus() } catch {}; Start-Sleep 2 }
        Save-Screen (Join-Path $dir 'hv_2.png')      # VM selected, Actions pane
        # open its Settings dialog
        $setBtn = Find-Element $root 'Settings...' 'Button'
        if (-not $setBtn) { $setBtn = Find-Element $root 'Settings...' 'Hyperlink' }
        if ($setBtn) { Invoke-Button $setBtn } else {
            if ($vmItem) { try { $vmItem.SetFocus() } catch {} }
            [System.Windows.Forms.SendKeys]::SendWait('+{F10}')
            Start-Sleep 2
            [System.Windows.Forms.SendKeys]::SendWait('s')
            Start-Sleep 1
            [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
        }
        Start-Sleep 6
        $dlg = Wait-Window 'Settings for' 60
        Focus-Window $dlg
        Start-Sleep 3
        foreach ($pair in @(@('Memory','hv_3'), @('Processor','hv_4'), @('Hard Drive','hv_5'), @('Network Adapter','hv_6'))) {
            $node = Find-Element $root $pair[0] 'TreeItem'
            if ($node) {
                try {
                    $sel = $node.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
                    $sel.Select()
                } catch { try { $node.SetFocus(); [System.Windows.Forms.SendKeys]::SendWait(' ') } catch {} }
                Start-Sleep 3
                Save-Screen (Join-Path $dir "$($pair[1]).png")
            }
        }
        [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        Start-Sleep 2
        # also capture the Virtual Switch Manager showing the virtual switch
        $act = Find-Element $root 'Virtual Switch Manager...' 'Button'
        if (-not $act) { $act = Find-Element $root 'Virtual Switch Manager...' 'Hyperlink' }
        if ($act) {
            Invoke-Button $act
            Start-Sleep 8
            Save-Screen (Join-Path $dir 'hv_7.png')
            [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
        }
    }
    default { throw "unknown scenario $Scenario" }
}
