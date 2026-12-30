Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Start-Process 'C:\Windows\system32\wbadmin.msc' | Out-Null
Start-Sleep 15
$root = [System.Windows.Automation.AutomationElement]::RootElement
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
foreach ($w in $wins) { Write-Host "WINDOW: $($w.Current.Name) [$($w.Current.ControlType.ProgrammaticName)]" }
$con = $null
foreach ($w in $wins) { if ($w.Current.Name -like '*Windows Server Backup*') { $con = $w } }
if ($con) {
    Write-Host "console found: $($con.Current.Name)"
    foreach ($t in @('Button','MenuItem','Hyperlink','TabItem')) {
        $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::$t)
        $els = $con.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
        foreach ($e in $els) { Write-Host ("  {0}: '{1}'" -f $t, $e.Current.Name) }
    }
}
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
New-Item -ItemType Directory -Force -Path 'C:\lab\shots' | Out-Null
$bmp.Save('C:\lab\shots\diag.png', [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
