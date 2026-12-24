# Prueba con un servicio HTTP ajeno, exclusivamente en un runner efímero.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP) { throw 'Solo runner CI efímero' }
$root = Join-Path $env:RUNNER_TEMP 'VigiaPuertoAjeno'
$fakeLog = Join-Path $env:RUNNER_TEMP 'vigia-falso-rutas.txt'
$localDir = Join-Path $env:LOCALAPPDATA 'VIGIA'
$data = Join-Path $localDir 'datos'
$exe = (Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*TodoEnUno-x64.exe' | Select-Object -First 1).FullName
if (-not $exe) { throw 'Falta instalador candidato' }
$fake = $null; $process = $null
. (Join-Path $env:GITHUB_WORKSPACE 'scripts\windows\create-initial-account-ci.ps1')
try {
  $install = Start-Process -FilePath $exe -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=red',"/DIR=$root") -Wait -PassThru
  if ($install.ExitCode -ne 0) { throw 'Falló instalación aislada' }
  $app = Join-Path $root 'lexair_geo.exe'
  $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  $prefs = Join-Path (Join-Path $env:APPDATA $vi.CompanyName) $vi.ProductName
  New-Item -ItemType Directory -Force $prefs,$localDir | Out-Null
  '{"flutter.lexair.asistenteCompletado":true}' | Set-Content (Join-Path $prefs 'shared_preferences.json') -Encoding utf8NoBOM
  $fake = Start-Job -ArgumentList $fakeLog -ScriptBlock {
    param($log)
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 3000)
    $listener.Start()
    try {
      while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
          $stream = $client.GetStream()
          $buf = New-Object byte[] 4096
          $n = $stream.Read($buf, 0, $buf.Length)
          if ($n -gt 0) {
            $first = ([System.Text.Encoding]::ASCII.GetString($buf,0,$n) -split "`r`n")[0]
            Add-Content -LiteralPath $log -Value $first
            $payload = '{"status":"ok"}'
            $reply = "HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: $($payload.Length)`r`nConnection: close`r`n`r`n$payload"
            $bytes = [System.Text.Encoding]::ASCII.GetBytes($reply)
            $stream.Write($bytes,0,$bytes.Length)
          }
        } finally { $client.Close() }
      }
    } finally { $listener.Stop() }
  }
  $online = $false
  for ($i=0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 1
    try { $r = Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live'; if ($r.status -eq 'ok') { $online=$true; break } } catch {}
  }
  if (-not $online) { throw 'El servicio falso no inició' }
  # Simula variables heredadas ajenas. No deben redirigir las migraciones ni
  # inyectar opciones de conexión a la base de prueba.
  $env:MIGRATION_DATABASE_URL = 'postgres://invalid@127.0.0.1:1/nonexistent'
  $env:PGSERVICE = 'servicio-ficticio-inexistente'
  $env:PGOPTIONS = '-c default_transaction_read_only=on'
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  Remove-Item Env:MIGRATION_DATABASE_URL, Env:PGSERVICE, Env:PGOPTIONS -ErrorAction SilentlyContinue
  New-VigiaCiAccount $process $localDir 'ci-operator' 'Temporary-CI-8192'
  $online = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { $r = Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3001/api/v1/health/live'; if ($r.status -eq 'ok') { $online=$true; break } } catch {}
    if ($process.HasExited) { throw 'VIGÍA terminó durante el arranque' }
  }
  if (-not $online) { throw 'La API propia no inició en el puerto siguiente' }
  $startupLog = Join-Path $localDir 'logs\arranque.log'
  $verified = $false
  for ($i=0; $i -lt 30; $i++) {
    if ((Test-Path $startupLog) -and (Select-String -Quiet -Path $startupLog -SimpleMatch 'Servidor integrado listo en http://127.0.0.1:3001')) { $verified=$true; break }
    Start-Sleep -Seconds 1
  }
  if (-not $verified) { throw 'El cliente no verificó el servidor propio' }
  $body = @{username='ci-operator';password='Temporary-CI-8192';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $body 'http://127.0.0.1:3001/api/v1/auth/login'
  if (-not $auth.token) { throw 'No se pudo acceder al API real' }
  if ((Test-Path $fakeLog) -and (Select-String -Path $fakeLog -Quiet -Pattern '/api/v1/auth')) { throw 'Se enviaron credenciales al servicio ajeno' }
  Stop-Process -Id $process.Id -Force
  $process.WaitForExit()
  $closed = $false
  for ($i=0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 1
    $node = Join-Path $root 'servidor\node\node.exe'
    $owned = @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node })
    if ($owned.Count -eq 0) { $closed=$true; break }
  }
  if (-not $closed) { throw 'Los procesos Node propios no finalizaron al cerrar el cliente' }
  Write-Host 'Servicio ajeno rechazado, API propia verificada y procesos propios cerrados al salir.'
} finally {
  Remove-Item Env:MIGRATION_DATABASE_URL, Env:PGSERVICE, Env:PGOPTIONS -ErrorAction SilentlyContinue
  if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
  $pgctl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $pgctl) -and (Test-Path (Join-Path $data 'PG_VERSION'))) { & $pgctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object {
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
  }
  if ($fake) { Stop-Job $fake -ErrorAction SilentlyContinue; Remove-Job $fake -Force -ErrorAction SilentlyContinue }
}
