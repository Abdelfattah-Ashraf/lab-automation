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

function Get-Shot([string]$vmName, [string]$user, [string]$scenario, [string]$name, [string]$a1 = '', [string]$a2 = '', [int]$wait = 40) {
    Ensure-Console $vmName
    $guestPng = "C:\lab\shots\$name.png"
    $args = "-Scenario $scenario -Out `"$guestPng`""
    if ($a1) { $args += " -Arg1 `"$a1`"" }
    if ($a2) { $args += " -Arg2 `"$a2`"" }
    Invoke-InSession $vmName $user 'C:\lab\capture.ps1' $args $wait
    $local = "C:\lab\shots\$name.png"
    $ok = Copy-FromGuest $vmName $user $guestPng $local
    if ($ok) { Write-Host "shot $name : $((Get-Item $local).Length) bytes" } else { Write-Host "shot $name : MISSING" }
}
