param(
  [switch]$All,
  [switch]$Sensor,
  [switch]$Tunnel,
  [switch]$Status,
  [switch]$InstallTask,
  [switch]$RemoveTask,
  [switch]$Stop,
  [string]$ServerHost = '212.108.82.12',
  [int]$ServerPort = 2222,
  [string]$ServerUser = 'pplx-bridge',
  [string]$KeyPath = "$env:USERPROFILE\OneDrive\Desktop\ioainet_io\ioainet_tunnel_win_ed25519.txt",
  [string]$BridgeIp = '172.21.0.1',
  [int]$McpPort = 8410,
  [int]$LocalMcpPort = 8000
)
$ErrorActionPreference = 'Stop'
$TaskName = 'ioainet-pplx-bridge'
$KnownHosts = "$env:USERPROFILE\.ssh\known_hosts_ioainet"

function Test-Command($name) { $null -ne (Get-Command $name -ErrorAction SilentlyContinue) }
function Resolve-Pwm {
  if (Test-Command pwm) { return 'pwm' }
  if (Test-Command uv) {
    try {
      $bin = (& uv tool dir --bin 2>$null | Select-Object -First 1)
      if ($bin -and (Test-Path $bin)) {
        $env:Path = "$bin;$env:Path"
        if (Test-Command pwm) { return 'pwm' }
      }
    } catch { }
  }
  return $null
}
function Test-McpPort {
  $c = New-Object System.Net.Sockets.TcpClient
  try { $r = $c.BeginConnect('127.0.0.1', $LocalMcpPort, $null, $null); if (-not $r.AsyncWaitHandle.WaitOne(1500)) { return $false }; $c.EndConnect($r); return $true } catch { return $false } finally { $c.Close() }
}
function Start-Sensor {
  $pwm = Resolve-Pwm
  if (-not $pwm) { throw 'pwm not installed' }
  $env:PWM_CONNECTORS_ENABLED = '0'
  & $pwm serve-mcp --transport streamable-http
}
function Start-Tunnel {
  if (-not (Test-Path $KeyPath)) { throw "no key: $KeyPath" }
  if (-not (Test-Command ssh)) { throw 'no ssh.exe' }
  $sshArgs = @('-N', '-T', '-o', 'ExitOnForwardFailure=yes', '-o', 'ServerAliveInterval=30', '-o', 'ServerAliveCountMax=3', '-o', 'StrictHostKeyChecking=accept-new', '-o', "UserKnownHostsFile=$KnownHosts", '-R', "$BridgeIp`:$McpPort`:127.0.0.1`:$LocalMcpPort", '-i', $KeyPath, '-p', "$ServerPort", "$ServerUser@$ServerHost")
  Write-Host ("tunnel: {0}:{1} -> 127.0.0.1:{2} via {3}@{4}:{5}" -f $BridgeIp, $McpPort, $LocalMcpPort, $ServerUser, $ServerHost, $ServerPort)
  & ssh @sshArgs
}
function Stop-Tunnel {
  $needle = "$BridgeIp`:$McpPort`:127.0.0.1`:$LocalMcpPort"
  Get-CimInstance Win32_Process -Filter "Name='ssh.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine -match [regex]::Escape($needle) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
function Stop-Sensor {
  Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine -match 'serve-mcp' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
function Show-Status {
  $pwm = Resolve-Pwm
  Write-Host ("pwm: {0}" -f $(if ($pwm) { (& $pwm --version 2>$null | Select-Object -First 1) } else { 'no' }))
  Write-Host ("sensor port 127.0.0.1:{0}: {1}" -f $LocalMcpPort, $(if (Test-McpPort) { 'up' } else { 'down' }))
  $tun = Get-CimInstance Win32_Process -Filter "Name='ssh.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match [regex]::Escape($BridgeIp + ':' + $McpPort) }
  Write-Host ("tunnel: {0}" -f $(if ($tun) { 'running' } else { 'no' }))
  $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  Write-Host ("task {0}: {1}" -f $TaskName, $(if ($task) { $task.State } else { 'absent' }))
}
function Install-Task {
  $user = "$env:USERDOMAIN\$env:USERNAME"
  $arg = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -All"
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
  $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'ioainet Perplexity sensor bridge (laptop -> ioainet VPS reverse SSH)' -Force | Out-Null
  Write-Host "task installed: $TaskName"
}

if ($Status -or (-not $All -and -not $Sensor -and -not $Tunnel -and -not $InstallTask -and -not $RemoveTask -and -not $Stop)) { Show-Status; return }
if ($InstallTask) { Install-Task; return }
if ($RemoveTask) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue; Write-Host "task removed: $TaskName"; return }
if ($Stop) { Stop-Tunnel; Stop-Sensor; Write-Host 'stopped'; return }
if ($Sensor) { Start-Sensor; return }
if ($Tunnel) { Start-Tunnel; return }
if ($All) {
  if (-not (Test-Command ssh)) { throw 'no ssh.exe' }
  if (-not (Test-Path $KeyPath)) { throw "no key: $KeyPath" }
  if (-not (Test-McpPort)) {
    if (-not (Resolve-Pwm)) { throw 'pwm not installed' }
    Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"", '-Sensor') | Out-Null
    Start-Sleep -Seconds 3
  }
  while ($true) {
    try { Start-Tunnel } catch { Write-Host ("tunnel error: " + $_.Exception.Message) }
    Start-Sleep -Seconds 5
  }
}
