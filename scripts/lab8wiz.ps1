# Lab 8 attempt 5: select "Local Backup" in the tree so the Actions pane fills, then drive the real wizards.
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$dir = 'C:\lab'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
$log = Join-Path $dir 'log.txt'
function L($m) { $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m; Write-Host $s; Add-Content -Path $log -Value $s }
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class W {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  public static int[] Get(IntPtr h) { RECT r; if (!GetWindowRect(h, out r)) return null; return new int[]{r.Left,r.Top,r.Right,r.Bottom}; }
}
public class M {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, int e);
  public static void Click(int x, int y) { SetCursorPos(x,y); System.Threading.Thread.Sleep(250); mouse_event(0x0002,0,0,0,0); System.Threading.Thread.Sleep(100); mouse_event(0x0004,0,0,0,0); }
}
"@ -ErrorAction SilentlyContinue
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Grab([string]$path) {
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
}
function Shot([string]$name, [string]$titlePart) {
    $p = $null
    if ($titlePart) { $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1 }
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $ok = $false
    if ($p) {
        $a = [W]::Get($p.MainWindowHandle)
        if ($a) {
            $x = [Math]::Max(0, $a[0]-$vs.X); $y = [Math]::Max(0, $a[1]-$vs.Y)
            $w = [Math]::Min($vs.Width-$x, $a[2]-$a[0]); $h = [Math]::Min($vs.Height-$y, $a[3]-$a[1])
            if ($w -gt 300 -and $h -gt 200) {
                $c = New-Object System.Drawing.Bitmap $w, $h; $g2 = [System.Drawing.Graphics]::FromImage($c)
                $g2.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0,0,$w,$h), (New-Object System.Drawing.Rectangle $x,$y,$w,$h), [System.Drawing.GraphicsUnit]::Pixel)
                $c.Save((Join-Path $dir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png); $g2.Dispose(); $c.Dispose(); $ok = $true
            }
        }
    }
    $g.Dispose(); $bmp.Dispose()
    if (-not $ok) { Grab (Join-Path $dir "$name.png") }
    L ("shot $name window=$ok title='$($p.MainWindowTitle)'")
}
function Find-El([string]$name, [string]$type) {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    if ($type) { $t = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type); $c = New-Object System.Windows.Automation.AndCondition($c, $t) }
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $c)
}
function Press([string]$k, [int]$w = 3) { [System.Windows.Forms.SendKeys]::SendWait($k); Start-Sleep $w }
function Front([string]$t) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$t*" } | Select-Object -First 1
    if ($p) { [W]::ShowWindow($p.MainWindowHandle, 3) | Out-Null; [W]::SetForegroundWindow($p.MainWindowHandle) | Out-Null; Start-Sleep 1 }
    return $p
}

function ClickEl($el) {
    if (-not $el) { return $false }
    try {
        $b = $el.Current.BoundingRectangle
        $cx = [int]($b.X + $b.Width/2); $cy = [int]($b.Y + $b.Height/2)
        [M]::Click($cx, $cy); return $true
    } catch { return $false }
}
function Find-Contains([string]$frag) {
    $out = $null
    foreach ($e in $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        try { if ($e.Current.Name -like "*$frag*" -and $e.Current.Name.Length -lt 60) { $out = $e; break } } catch {}
    }
    return $out
}
function HasW([string]$t) { return [bool](Get-Process | Where-Object { $_.MainWindowTitle -like "*$t*" }) }
function Titles { L ("windows: " + ((Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object { $_.MainWindowTitle }) -join ' || ')) }

L '--- prep disk ---'
@('create vdisk file="C:\lab\backupdisk.vhd" maximum=20000 type=expandable','select vdisk file="C:\lab\backupdisk.vhd"','attach vdisk','exit') | Set-Content -Encoding ascii (Join-Path $dir 'd.txt')
diskpart /s (Join-Path $dir 'd.txt') 2>&1 | ForEach-Object { L ("dp: $_") }
Start-Sleep 3
$d = Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' -or ($_.BusType -eq 'File Backed Virtual' -and -not $_.IsBoot) } | Select-Object -First 1
if (-not $d) { $d = Get-Disk | Where-Object { -not $_.IsBoot -and -not $_.IsSystem } | Select-Object -First 1 }
L ("target disk: " + $(if ($d) { "$($d.Number) $($d.PartitionStyle) $([int]($d.Size/1GB))GB" } else { 'none' }))
if ($d) {
    try { if ($d.PartitionStyle -eq 'RAW') { Initialize-Disk -Number $d.Number -PartitionStyle MBR -ErrorAction Stop } } catch { L ("init: " + $_.Exception.Message) }
    try {
        $part = New-Partition -DiskNumber $d.Number -UseMaximumSize -AssignDriveLetter -ErrorAction Stop
        Start-Sleep 2
        Format-Volume -DriveLetter $part.DriveLetter -FileSystem NTFS -NewFileSystemLabel 'BackupDisk01' -Confirm:$false -Force -ErrorAction Stop | Out-Null
        L ("formatted letter: " + $part.DriveLetter)
    } catch { L ("part/format: " + $_.Exception.Message) }
}
L ("volumes: " + ((Get-Volume | ForEach-Object { "$($_.DriveLetter):$($_.FileSystemLabel)" }) -join ' '))
New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Reports' | Out-Null
Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.' -Encoding UTF8
Set-Content 'C:\Information_Systems_Department\Reports\Q4_Summary.txt' 'Q4 summary - lab test file.' -Encoding UTF8
Install-WindowsFeature Windows-Server-Backup -IncludeManagementTools | ForEach-Object { L ("feature: " + $_.Success) }
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/start /output C:\lab\psr.zip /gui 0 /arcd 0 /sc 1'
Start-Sleep 2
L '--- wsb console ---'
Start-Process 'C:\Windows\System32\wbadmin.msc'
$p = $null
for ($i=0; $i -lt 60; $i++) { $p = Get-Process | Where-Object { $_.MainWindowTitle -like '*Windows Server Backup*' } | Select-Object -First 1; if ($p) { break }; Start-Sleep 2 }
Start-Sleep 10
$wp = Front 'Windows Server Backup'
Start-Sleep 3
$r = [W]::Get($wp.MainWindowHandle)
L ("wsb rect: " + ($r -join ','))
Shot 'w00_console' 'Windows Server Backup'
L '--- select Local Backup node ---'
$node = Find-Contains 'Local Backup'
L ("local backup element: " + [bool]$node)
if ($node) { $null = ClickEl $node; Start-Sleep 4 } else {
    foreach ($yy in 88,94,100,106,112,118) { [M]::Click(($r[0]+70), ($r[1]+$yy)); Start-Sleep 2 }
}
L 'waiting for the snap-in to read backup data'
Start-Sleep 25
Shot 'w01_localbackup' 'Windows Server Backup'
Titles
$x = $r[2] - 90
$found = -1
foreach ($dy in 160,136,184,208,232,112,256) {
    [M]::Click($x, ($r[1] + $dy)); Start-Sleep 6
    if (HasW 'Backup Once') { $found = $dy; break }
    if (HasW 'Backup Schedule') { L "hit schedule wizard, closing"; Press '{ESC}' 3 }
    Shot ("m_$dy") 'Windows Server Backup'
}
L ("backup once row dy=$found")
Titles
Shot 'w02_wizardopen' 'Backup Once'
Titles
if (HasW 'Backup Once') {
    Front 'Backup Once' | Out-Null
    Start-Sleep 2
    Shot 'w03_page1' 'Backup Once'
    Press '%N' 5; Shot 'w04_config' 'Backup Once'
    $r2 = Find-El 'Custom' 'RadioButton'
    L ("custom radio: " + [bool]$r2)
    if ($r2) { $r2.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 2 }
    Shot 'w05_custom' 'Backup Once'
    Press '%N' 5; Shot 'w06_items' 'Backup Once'
    $add = Find-El 'Add Items' 'Button'
    L ("add items: " + [bool]$add)
    if ($add) { $add.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 6 }
    Shot 'w07_additems' 'Select Items'
    $t = Find-El 'Local Disk (C:)' 'TreeItem'
    if ($t) { try { $t.SetFocus(); Press '{RIGHT}' 2 } catch { L 'tree focus failed' } }
    $n = Find-El 'Information_Systems_Department' 'TreeItem'
    L ("folder node: " + [bool]$n)
    if ($n) { try { $n.SetFocus(); Start-Sleep 1; Press ' ' 2 } catch { L 'tick failed' } }
    Shot 'w08_ticked' 'Select Items'
    $ok = Find-El 'OK' 'Button'
    if ($ok) { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 4 }
    Shot 'w09_selected' 'Backup Once'
    Press '%N' 5; Shot 'w10_desttype' 'Backup Once'
    Press '%N' 5; Shot 'w11_destlist' 'Backup Once'
    $cb = $null
    foreach ($nm in @('BackupDisk01','B:','Local disk (Disk 1)')) { if (-not $cb) { $cb = Find-El $nm 'CheckBox' }; if (-not $cb) { $cb = Find-El $nm $null } }
    L ("dest check: " + [bool]$cb)
    if ($cb) { try { $cb.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); Start-Sleep 3 } catch { try { $cb.SetFocus(); Press ' ' 2 } catch { L 'toggle failed' } } }
    Shot 'w12_destticked' 'Backup Once'
    Press '%N' 5; Shot 'w13_advanced' 'Backup Once'
    Press '%N' 5; Shot 'w14_confirm' 'Backup Once'
    Press '%B' 20; Shot 'w15_progress' 'Backup Once'
    Start-Sleep 45; Shot 'w16_progress2' 'Backup Once'
    Start-Sleep 60; Shot 'w17_done' 'Backup Once'
    Press '{ESC}' 3
}
L '--- recovery wizard ---'
$null = Front 'Windows Server Backup'
Start-Sleep 2
$node = Find-Contains 'Local Backup'
if ($node) { $null = ClickEl $node; Start-Sleep 6 }
Start-Sleep 8
$rf = -1
$x = $r[2] - 90
foreach ($dy in 184,208,160,232,256,136) {
    [M]::Click($x, ($r[1] + $dy)); Start-Sleep 6
    if (HasW 'Recovery') { $rf = $dy; break }
    if (HasW 'Backup Once' -or (HasW 'Backup Schedule')) { Press '{ESC}' 3 }
    Shot ("rm_$dy") 'Windows Server Backup'
}
L ("recover row dy=$rf")
Titles
Shot 'w18_rpage1' 'Recovery Wizard'
if (HasW 'Recovery') {
    Front 'Recovery Wizard' | Out-Null
    Start-Sleep 2
    Shot 'w19_rpage1' 'Recovery Wizard'
    Press '%N' 5; Shot 'w20_rlocation' 'Recovery Wizard'
    Press '%N' 8; Shot 'w21_rdate' 'Recovery Wizard'
    Press '%N' 8; Shot 'w22_rtype' 'Recovery Wizard'
    Press '%N' 6; Shot 'w23_ritems' 'Recovery Wizard'
    Press '%N' 6; Shot 'w24_ropts' 'Recovery Wizard'
    Press '%N' 6; Shot 'w25_rconfirm' 'Recovery Wizard'
    Press '%R' 25; Shot 'w26_rprogress' 'Recovery Wizard'
    Start-Sleep 40; Shot 'w27_rdone' 'Recovery Wizard'
}
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/stop'
Start-Sleep 5
Get-ChildItem $dir | ForEach-Object { L ("file " + $_.Name + " " + $_.Length) }
