# Lab 8 attempt 2: open the real Windows Server Backup wizards with the keyboard (Actions menu), capture every page.
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$dir = 'C:\lab'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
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
"@ -ErrorAction SilentlyContinue
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Grab([string]$path) {
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
}
function Shot([string]$name, [string]$titlePart) {
    $p = $null
    if ($titlePart) { $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1 }
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $vs.Width, $vs.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($vs.X, $vs.Y, 0, 0, $bmp.Size)
    $ok = $false
    if ($p) {
        $a = [W]::Get($p.MainWindowHandle)
        if ($a) {
            $x = [Math]::Max(0, $a[0]-$vs.X); $y = [Math]::Max(0, $a[1]-$vs.Y)
            $w = [Math]::Min($vs.Width-$x, $a[2]-$a[0]); $h = [Math]::Min($vs.Height-$y, $a[3]-$a[1])
            if ($w -gt 300 -and $h -gt 200) {
                $c = New-Object System.Drawing.Bitmap $w, $h
                $g2 = [System.Drawing.Graphics]::FromImage($c)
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

L '--- prep ---'
$dp = Join-Path $dir 'd.txt'
@('create vdisk file="C:\lab\backupdisk.vhd" maximum=20000 type=expandable','select vdisk file="C:\lab\backupdisk.vhd"','attach vdisk','select disk 1','clean','create partition primary','format fs=ntfs quick label=BackupDisk01','assign letter=B','list volume','exit') | Set-Content -Encoding ascii $dp
diskpart /s $dp 2>&1 | ForEach-Object { L ("dp: $_") }
L ("volumes: " + ((Get-Volume | ForEach-Object { $_.DriveLetter }) -join ','))
New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Reports' | Out-Null
Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.' -Encoding UTF8
Set-Content 'C:\Information_Systems_Department\Reports\Q4_Summary.txt' 'Q4 summary - lab test file.' -Encoding UTF8
Install-WindowsFeature Windows-Server-Backup -IncludeManagementTools | ForEach-Object { L ("feature: " + $_.Success) }
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/start /output C:\lab\psr.zip /gui 0 /arcd 0 /sc 1'
L '--- wsb console ---'
Start-Process 'C:\Windows\System32\wbadmin.msc'
$p = $null
for ($i=0; $i -lt 60; $i++) { $p = Get-Process | Where-Object { $_.MainWindowTitle -like '*Windows Server Backup*' } | Select-Object -First 1; if ($p) { break }; Start-Sleep 2 }
Start-Sleep 10
Front 'Windows Server Backup' | Out-Null
Start-Sleep 3
Shot 'w00_console' 'Windows Server Backup'
L '--- diagnose UIA tree ---'
$walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
function Dump($el, $depth) {
    if ($depth -gt 4 -or -not $el) { return }
    $kids = $el.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($k in $kids) {
        try { L ("uia " + ('  ' * $depth) + $k.Current.ControlType.ProgrammaticName + " | " + $k.Current.ClassName + " | " + $k.Current.Name) } catch {}
        Dump $k ($depth + 1)
    }
}
$wsb = $null
foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    try { if ($w.Current.Name -like '*Windows Server Backup*') { $wsb = $w } } catch {}
}
L ("wsb window found: " + [bool]$wsb)
if ($wsb) { Dump $wsb 0 }
function Titles { L ("windows: " + ((Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object { $_.MainWindowTitle }) -join ' || ')) }
Titles
L '--- try 1: uia element whose name contains Backup Once ---'
$hit = $null
if ($wsb) {
    foreach ($e in $wsb.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        try { if ($e.Current.Name -like 'Backup Once*') { $hit = $e; break } } catch {}
    }
}
L ("contains-hit: " + [bool]$hit + " type=" + $(if ($hit) { $hit.Current.ControlType.ProgrammaticName } else { '' }))
if ($hit) {
    try { $hit.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { try { $hit.SetFocus(); Press '{ENTER}' 6 } catch { L 'invoke/enter failed' } }
    Start-Sleep 8
}
Titles
Shot 'w03_wizardopen' 'Backup Once'
if (-not (Get-Process | Where-Object { $_.MainWindowTitle -like '*Backup Once*' })) {
    L '--- try 2: keyboard Actions menu ---'
    Front 'Windows Server Backup' | Out-Null
    Start-Sleep 2
    Press '%a' 2
    Shot 'w01_actionsmenu' ''
    Titles
    foreach ($k in @('{DOWN}','{DOWN}','{DOWN}','{DOWN}')) { Press $k 1; Shot ('w02_menu' + ($k -replace '[^A-Z]','')) '' }
    Press '{ENTER}' 8
    Titles
    Shot 'w04_wizardopen2' 'Backup Once'
}
if (-not (Get-Process | Where-Object { $_.MainWindowTitle -like '*Backup Once*' })) {
    L '--- try 3: focus actions pane with Tab then arrows ---'
    Front 'Windows Server Backup' | Out-Null
    Start-Sleep 1
    foreach ($i in 1..6) { Press '{TAB}' 1 }
    Shot 'w04b_tabbed' 'Windows Server Backup'
    Press '{DOWN}' 1; Press '{DOWN}' 1
    Press '{ENTER}' 8
    Titles
    Shot 'w04c_entered' 'Backup Once'
}
Front 'Backup Once' | Out-Null
Start-Sleep 2
Shot 'w05_page1' 'Backup Once'
Press '%N' 5
Shot 'w06_config' 'Backup Once'
$r = Find-El 'Custom' 'RadioButton'
L ("custom radio: " + [bool]$r)
if ($r) { $r.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 2 }
Shot 'w07_custom' 'Backup Once'
Press '%N' 5
Shot 'w08_items' 'Backup Once'
$add = Find-El 'Add Items' 'Button'
L ("add items: " + [bool]$add)
if ($add) { $add.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 6 }
Shot 'w09_additems' 'Select Items'
$t = Find-El 'Local Disk (C:)' 'TreeItem'
if ($t) { try { $t.SetFocus(); Press '{RIGHT}' 2 } catch { L 'tree focus failed' } }
$n = Find-El 'Information_Systems_Department' 'TreeItem'
L ("folder node: " + [bool]$n)
if ($n) { try { $n.SetFocus(); Start-Sleep 1; Press ' ' 2 } catch { L 'tick failed' } }
Shot 'w10_ticked' 'Select Items'
$ok = Find-El 'OK' 'Button'
if ($ok) { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 4 }
Shot 'w11_selected' 'Backup Once'
Press '%N' 5
Shot 'w12_desttype' 'Backup Once'
Press '%N' 5
Shot 'w13_destlist' 'Backup Once'
$cb = $null
foreach ($nm in @('BackupDisk01','B:','Local disk (Disk 1)','BackupDisk01 (B:)')) { if (-not $cb) { $cb = Find-El $nm 'CheckBox' }; if (-not $cb) { $cb = Find-El $nm $null } }
L ("dest check: " + [bool]$cb)
if ($cb) { try { $cb.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); Start-Sleep 3 } catch { try { $cb.SetFocus(); Press ' ' 2 } catch { L 'toggle failed' } } }
Shot 'w14_destticked' 'Backup Once'
Press '%N' 5
Shot 'w15_advanced' 'Backup Once'
Press '%N' 5
Shot 'w16_confirm' 'Backup Once'
Press '%B' 15
Shot 'w17_progress' 'Backup Once'
Start-Sleep 45
Shot 'w18_progress2' 'Backup Once'
Start-Sleep 60
Shot 'w19_done' 'Backup Once'
L '--- recovery wizard ---'
Front 'Windows Server Backup' | Out-Null
Start-Sleep 3
$rb = Find-El 'Recover...' 'Hyperlink'
if (-not $rb) { $rb = Find-El 'Recover...' $null }
L ("uia recover: " + [bool]$rb)
if ($rb) { try { $rb.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 8 } catch { L 'recover invoke failed' } }
if (-not (Get-Process | Where-Object { $_.MainWindowTitle -like '*Recovery*' })) {
    Front 'Windows Server Backup' | Out-Null
    Press '%a' 2
    Press '{DOWN}' 1; Press '{DOWN}' 1; Press '{DOWN}' 1
    Shot 'w20_rmenu' ''
    Press '{ENTER}' 8
}
Front 'Recovery Wizard' | Out-Null
Start-Sleep 2
Shot 'w21_rpage1' 'Recovery Wizard'
Press '%N' 5
Shot 'w22_rlocation' 'Recovery Wizard'
Press '%N' 8
Shot 'w23_rdate' 'Recovery Wizard'
Press '%N' 8
Shot 'w24_rtype' 'Recovery Wizard'
Press '%N' 6
Shot 'w25_ritems' 'Recovery Wizard'
Press '%N' 6
Shot 'w26_ropts' 'Recovery Wizard'
Press '%N' 6
Shot 'w27_rconfirm' 'Recovery Wizard'
Press '%R' 25
Shot 'w28_rprogress' 'Recovery Wizard'
Start-Sleep 40
Shot 'w29_rdone' 'Recovery Wizard'
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/stop'
Start-Sleep 5
Get-ChildItem $dir | ForEach-Object { L ("file " + $_.Name + " " + $_.Length) }
