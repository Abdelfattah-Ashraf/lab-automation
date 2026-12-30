# Lab 8 through the Windows Server Backup console and its wizards, saving each required screenshot.
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class W8 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint c, int e);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    public static int[] Get(IntPtr h) { RECT r; if (!GetWindowRect(h, out r)) return null; return new int[] { r.Left, r.Top, r.Right, r.Bottom }; }
    public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(250); mouse_event(2,0,0,0,0); System.Threading.Thread.Sleep(120); mouse_event(4,0,0,0,0); }
}
"@ -ErrorAction SilentlyContinue

$shots = 'C:\lab\shots'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
function Log($m) { Write-Host $m }

function Save-Window([string]$path, [string]$titlePart) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $done = $false
    if ($p) {
        $a = [W8]::Get($p.MainWindowHandle)
        if ($a) {
            $x = [Math]::Max(0, $a[0] - $b.X); $y = [Math]::Max(0, $a[1] - $b.Y)
            $w = [Math]::Min($b.Width - $x, $a[2] - $a[0]); $h = [Math]::Min($b.Height - $y, $a[3] - $a[1])
            if ($w -gt 200 -and $h -gt 150) {
                $crop = New-Object System.Drawing.Bitmap $w, $h
                $g2 = [System.Drawing.Graphics]::FromImage($crop)
                $g2.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0,0,$w,$h), (New-Object System.Drawing.Rectangle $x,$y,$w,$h), [System.Drawing.GraphicsUnit]::Pixel)
                $crop.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $g2.Dispose(); $crop.Dispose(); $done = $true
            }
        }
    }
    $g.Dispose(); $bmp.Dispose()
    if (-not $done) { $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.X,$b.Y,0,0,$bmp.Size); $bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose() }
    Log "saved $path $((Get-Item $path).Length)"
}

function Find-El($root, [string]$name, [string]$type) {
    $cond = New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)),
        (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type)))
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
}
function Click-El($el) {
    if (-not $el) { return $false }
    try { $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { Log "invoke failed: $($_.Exception.Message)"; return $false }
}
function Select-El($el) {
    if (-not $el) { return $false }
    try { $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return $true } catch { return $false }
}
function Top-Win([string]$part) {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($c in $all) { if ($c.Current.Name -like "*$part*") { return $c } }
    return $null
}
function Click-Tree($win, [string]$name) {
    $el = Find-El $win $name 'TreeItem'
    if ($el) { Select-El $el | Out-Null; return $true }
    return $false
}

# ---------- console ----------
Start-Process 'C:\Windows\system32\wbadmin.msc' | Out-Null
Start-Sleep 12
$con = Top-Win 'Windows Server Backup'
if (-not $con) { Log 'console did not open'; exit 1 }
Log 'console open'

# frame 2: Select Items for Backup
# the Actions pane is not exposed to UI Automation: drive it from the keyboard
[W8]::SetForegroundWindow($con.Current.NativeWindowHandle) | Out-Null
Start-Sleep 2
[System.Windows.Forms.SendKeys]::SendWait("%a")
Start-Sleep 2
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep 8
$wiz = Top-Win 'Backup Once'
if (-not $wiz) { Log 'wizard did not open'; exit 1 }
Click-El (Find-El $wiz 'Next >' 'Button') | Out-Null
Start-Sleep 4
$wiz = Top-Win 'Backup Once'
Select-El (Find-El $wiz 'Custom' 'RadioButton') | Out-Null
Click-El (Find-El $wiz 'Next >' 'Button') | Out-Null
Start-Sleep 4
$wiz = Top-Win 'Backup Once'
Click-El (Find-El $wiz 'Add Items' 'Button') | Out-Null
Start-Sleep 5
$dlg = Top-Win 'Select Items'
if ($dlg) {
    $node = Find-El $dlg 'Information_Systems_Department' 'TreeItem'
    if (-not $node) { $node = Find-El $dlg 'C:' 'TreeItem'; if ($node) { Select-El $node | Out-Null; Start-Sleep 2; $node = Find-El (Top-Win 'Select Items') 'Information_Systems_Department' 'TreeItem' } }
    if ($node) {
        try { $node.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch {}
        Select-El $node | Out-Null
        Start-Sleep 1
        [System.Windows.Forms.SendKeys]::SendWait(" ")
        Start-Sleep 2
    }
    Click-El (Find-El $dlg 'OK' 'Button') | Out-Null
    Start-Sleep 4
}
$wiz = Top-Win 'Backup Once'
Save-Window (Join-Path $shots 'lab8_2.png') 'Backup Once'

# frame 3: Select Backup Destination
Click-El (Find-El $wiz 'Next >' 'Button') | Out-Null
Start-Sleep 4
$wiz = Top-Win 'Backup Once'
Select-El (Find-El $wiz 'Local drives' 'RadioButton') | Out-Null
Click-El (Find-El $wiz 'Next >' 'Button') | Out-Null
Start-Sleep 5
$wiz = Top-Win 'Backup Once'
$combo = Find-El $wiz 'Backup destination:' 'ComboBox'
if (-not $combo) { $combo = $wiz.FindFirst([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ComboBox))) }
if ($combo) {
    try { $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch {}
    Start-Sleep 2
    $item = Find-El $combo 'BackupDisk (B:)' 'ListItem'
    if ($item) { Select-El $item | Out-Null }
    Start-Sleep 2
}
$wiz = Top-Win 'Backup Once'
Save-Window (Join-Path $shots 'lab8_3.png') 'Backup Once'

# run the backup
Click-El (Find-El $wiz 'Next >' 'Button') | Out-Null
Start-Sleep 5
$wiz = Top-Win 'Backup Once'
Click-El (Find-El $wiz 'Backup' 'Button') | Out-Null
Start-Sleep 20
# wait for completion (the Close button appears on the results page)
$deadline = (Get-Date).AddMinutes(12)
while ((Get-Date) -lt $deadline) {
    $w = Top-Win 'Backup Once'
    if ($w) {
        $close = Find-El $w 'Close' 'Button'
        if ($close) { Start-Sleep 5; break }
    }
    Start-Sleep 10
}
$wiz = Top-Win 'Backup Once'
Save-Window (Join-Path $shots 'lab8_4.png') 'Backup Once'
Click-El (Find-El $wiz 'Close' 'Button') | Out-Null
Start-Sleep 8
Save-Window (Join-Path $shots 'lab8_1.png') 'Windows Server Backup'
Log 'backup stage done'
