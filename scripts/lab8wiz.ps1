# Lab 8: drive the real Windows Server Backup wizards with UI Automation + SendKeys, capture every page as a window shot.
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

function Shot([string]$name, [string]$titlePart) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1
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
    L ("shot $name ok=$ok title='$($p.MainWindowTitle)'")
}
function Find-El([string]$name, [string]$type) {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
    if ($type) {
        $t = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$type)
        $c = New-Object System.Windows.Automation.AndCondition($c, $t)
    }
    return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $c)
}
function Press([string]$keys, [int]$wait = 3) { [System.Windows.Forms.SendKeys]::SendWait($keys); Start-Sleep $wait }
function FocusWin([string]$titlePart) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*$titlePart*" } | Select-Object -First 1
    if ($p) { [W]::SetForegroundWindow($p.MainWindowHandle) | Out-Null; Start-Sleep 1 }
    return $p
}

L '--- prep ---'
$vhd = Join-Path $dir 'backupdisk.vhd'
'create vdisk file="C:\lab\backupdisk.vhd" maximum=20000 type=fixed' | Out-File -Encoding ascii (Join-Path $dir 'd.txt')
'attach vdisk' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'select vdisk file="C:\lab\backupdisk.vhd"' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'online disk' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'select disk 1' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'clean' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'create partition primary' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'format fs=ntfs quick label=BackupDisk01' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'assign letter=B' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
'list volume' | Out-File -Encoding ascii -Append (Join-Path $dir 'd.txt')
diskpart /s (Join-Path $dir 'd.txt') | Out-File -Encoding ascii (Join-Path $dir 'diskpart.txt')
Get-Content (Join-Path $dir 'diskpart.txt') | ForEach-Object { L ("dp: $_") }
New-Item -ItemType Directory -Force -Path 'C:\Information_Systems_Department\Reports' | Out-Null
Set-Content 'C:\Information_Systems_Department\Reports\Monthly_Report.txt' 'Monthly report - lab test file.' -Encoding UTF8
Set-Content 'C:\Information_Systems_Department\Reports\Q4_Summary.txt' 'Q4 summary - lab test file.' -Encoding UTF8
Install-WindowsFeature Windows-Server-Backup -IncludeManagementTools | ForEach-Object { L ("feature: " + $_.Success) }
L '--- wsb console ---'
Start-Process 'C:\Windows\System32\wbadmin.msc'
$p = $null
for ($i=0; $i -lt 60; $i++) { $p = Get-Process | Where-Object { $_.MainWindowTitle -like '*Windows Server Backup*' } | Select-Object -First 1; if ($p) { break }; Start-Sleep 2 }
Start-Sleep 8
[W]::ShowWindow($p.MainWindowHandle, 3) | Out-Null
[W]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep 3
Shot 'w00_console' 'Windows Server Backup'

# start the screen recorder as insurance
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/start','/output','C:\lab\psr.zip','/gui','0','/arcd','0','/sc','1'
Start-Sleep 3

L '--- open one-time backup wizard ---'
$b = Find-El 'Backup Once...' 'Button'
if (-not $b) { $b = Find-El 'Backup Once...' $null }
L ("backup-once button: " + [bool]$b)
if ($b) { $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 6 }
FocusWin 'Backup Once' | Out-Null
Start-Sleep 2
Shot 'w01_start' 'Backup Once'
Press '%N' 5
Shot 'w02_config' 'Backup Once'
$r = Find-El 'Custom' 'RadioButton'
L ("custom radio: " + [bool]$r)
if ($r) { $r.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep 2 }
Shot 'w03_custom' 'Backup Once'
Press '%N' 5
Shot 'w04_items' 'Backup Once'
$add = Find-El 'Add Items' 'Button'
L ("add items: " + [bool]$add)
if ($add) { $add.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 5 }
Shot 'w05_additems' 'Select Items'
$t = Find-El 'Local Disk (C:)' 'TreeItem'
if ($t) { try { $t.SetFocus(); Press '{RIGHT}' 2 } catch { L 'tree focus failed' } }
$n = Find-El 'Information_Systems_Department' 'TreeItem'
L ("folder node: " + [bool]$n)
if ($n) { try { $n.SetFocus(); Start-Sleep 1; Press ' ' 2 } catch { L 'node tick failed' } }
Shot 'w06_ticked' 'Select Items'
$ok = Find-El 'OK' 'Button'
if ($ok) { $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 4 }
Shot 'w07_selected' 'Backup Once'
Press '%N' 5
Shot 'w08_desttype' 'Backup Once'
Press '%N' 5
Shot 'w09_destlist' 'Backup Once'
$cb = Find-El 'BackupDisk01' 'CheckBox'
if (-not $cb) { $cb = Find-El 'Local disk (Disk 1)' 'CheckBox' }
if (-not $cb) { $cb = Find-El 'B:' 'CheckBox' }
L ("dest checkbox: " + [bool]$cb)
if ($cb) { try { $cb.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); Start-Sleep 3 } catch { L 'toggle failed' } }
Shot 'w10_destticked' 'Backup Once'
Press '%N' 5
Shot 'w11_advanced' 'Backup Once'
Press '%N' 5
Shot 'w12_confirm' 'Backup Once'
Press '%B' 20
Shot 'w13_progress' 'Backup Once'
Start-Sleep 60
Shot 'w14_progress2' 'Backup Once'
Start-Sleep 90
Shot 'w15_done' 'Backup Once'
L '--- recovery wizard ---'
FocusWin 'Windows Server Backup' | Out-Null
Start-Sleep 2
$rb = Find-El 'Recover...' 'Button'
if (-not $rb) { $rb = Find-El 'Recover...' $null }
L ("recover button: " + [bool]$rb)
if ($rb) { $rb.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 6 }
FocusWin 'Recovery Wizard' | Out-Null
Shot 'w16_rstart' 'Recovery Wizard'
Press '%N' 5
Shot 'w17_rlocation' 'Recovery Wizard'
Press '%N' 8
Shot 'w18_rdate' 'Recovery Wizard'
Press '%N' 8
Shot 'w19_rtype' 'Recovery Wizard'
Press '%N' 6
Shot 'w20_ritems' 'Recovery Wizard'
Press '%N' 6
Shot 'w21_ropts' 'Recovery Wizard'
Press '%N' 6
Shot 'w22_rconfirm' 'Recovery Wizard'
Press '%R' 30
Shot 'w23_rprogress' 'Recovery Wizard'
Start-Sleep 45
Shot 'w24_rdone' 'Recovery Wizard'
Start-Process 'C:\Windows\System32\psr.exe' -ArgumentList '/stop'
Start-Sleep 5
Get-ChildItem $dir | ForEach-Object { L ("file " + $_.Name + " " + $_.Length) }
