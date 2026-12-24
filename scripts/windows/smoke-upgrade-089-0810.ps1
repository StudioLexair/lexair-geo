# Actualiza SOLO un runner CI efímero. Nunca usar para instalaciones reales.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP) { throw 'Solo runner CI efímero' }
$oldExe = Join-Path $env:RUNNER_TEMP 'Vigia-0.8.9-TodoEnUno-x64.exe'
$newExe = (Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter 'Vigia-0.8.10-TodoEnUno-x64.exe' | Select-Object -First 1).FullName
if (-not (Test-Path $oldExe) -or -not $newExe) { throw 'Faltan los dos instaladores de prueba' }
$root = Join-Path $env:RUNNER_TEMP 'VigiaUpgrade0810'
$localDir = Join-Path $env:LOCALAPPDATA 'VIGIA'
$data = Join-Path $localDir 'datos'
$process = $null
$process2 = $null
. (Join-Path $env:GITHUB_WORKSPACE 'scripts\windows\create-initial-account-ci.ps1')
try {
  $old = Start-Process -FilePath $oldExe -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=red',"/DIR=$root") -Wait -PassThru
  if ($old.ExitCode -ne 0) { throw "Instalación anterior falló: $($old.ExitCode)" }
  $app = Join-Path $root 'lexair_geo.exe'
  $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  if (-not $vi.ProductVersion.StartsWith('0.8.9')) { throw 'No es la versión anterior prevista' }
  $prefsDir = Join-Path (Join-Path $env:APPDATA $vi.CompanyName) $vi.ProductName
  New-Item -ItemType Directory -Force $prefsDir, $localDir | Out-Null
  '{"flutter.lexair.asistenteCompletado":true}' | Set-Content (Join-Path $prefsDir 'shared_preferences.json') -Encoding utf8NoBOM
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  New-VigiaCiAccount $process $localDir 'ci-operator' 'Temporary-CI-8192'
  $ok = $false
  for ($i=0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ok=$true; break } catch {}
    if ($process.HasExited) { throw '0.8.9 terminó antes de arrancar' }
  }
  if (-not $ok) { throw '0.8.9 no respondió' }
  $login = @{username='ci-operator';password='Temporary-CI-8192';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login 'http://127.0.0.1:3000/api/v1/auth/login'
  $headers = @{Authorization="Bearer $($auth.token)"}
  $change = @{currentPassword='Temporary-CI-8192';newPassword='Changed-CI-4769'} | ConvertTo-Json
  Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $change 'http://127.0.0.1:3000/api/v1/auth/change-password' | Out-Null
  $person = @{code='PRUEBA-UPDATE0810';givenNames='Ejemplo';familyNames='Actualizacion Ficticia';groups=@('B');dataSource='Prueba CI';consentStatus='not_required';
    location=@{lat=22.4;lon=-79.95;coordSource='map_pick';precisionLevel='high';addressGranularity='street';addressText='Calle ficticia de prueba'}} | ConvertTo-Json -Depth 5
  $created = Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $person 'http://127.0.0.1:3000/api/v1/persons'
  if (-not $created.id) { throw 'No se pudo crear la ficha ficticia en 0.8.9' }
  if (-not (Test-Path (Join-Path $data 'postmaster.pid'))) { throw 'Base de prueba no activa antes de la actualización' }
  Write-Host '0.8.9: cuenta y ficha con ubicación ficticias creadas.'
  $log = Join-Path $env:RUNNER_TEMP 'upgrade-089-0810.log'
  $upgrade = Start-Process -FilePath $newExe -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=red',"/DIR=$root", "/LOG=$log") -PassThru
  if (-not $upgrade.WaitForExit(600000)) { Stop-Process -Id $upgrade.Id -Force; throw 'Actualización excedió 10 minutos' }
  if ($upgrade.ExitCode -ne 0) { if (Test-Path $log) { Get-Content $log -Tail 80 }; throw "Actualización falló: $($upgrade.ExitCode)" }
  $process.Refresh()
  if (-not $process.HasExited -or (Test-Path (Join-Path $data 'postmaster.pid'))) { throw 'El instalador no detuvo la instalación anterior' }
  if (-not (Test-Path (Join-Path $data 'PG_VERSION'))) { throw 'No se conservó la base de prueba' }
  $vi2 = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  if (-not $vi2.ProductVersion.StartsWith('0.8.10')) { throw "Versión tras actualizar incorrecta: $($vi2.ProductVersion)" }
  $process2 = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  $ok = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ok=$true; break } catch {}
    if ($process2.HasExited) { throw '0.8.10 terminó antes de arrancar' }
  }
  if (-not $ok) { throw '0.8.10 no respondió tras actualizar' }
  $login2 = @{username='ci-operator';password='Changed-CI-4769';clientKind='windows'} | ConvertTo-Json
  $auth2 = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login2 'http://127.0.0.1:3000/api/v1/auth/login'
  $found = Invoke-RestMethod -Headers @{Authorization="Bearer $($auth2.token)"} 'http://127.0.0.1:3000/api/v1/persons?q=PRUEBA-UPDATE0810'
  $saved = @($found.items | Where-Object { $_.code -eq 'PRUEBA-UPDATE0810' })
  if ($saved.Count -ne 1 -or $saved[0].id -ne $created.id -or [math]::Abs($saved[0].location.lat - 22.4) -gt 0.00001 -or [math]::Abs($saved[0].location.lon - (-79.95)) -gt 0.00001) { throw 'La ficha o ubicación ficticia no sobrevivió a la actualización' }
  $psql = Join-Path $root 'servidor\pg\bin\psql.exe'
  $roads = [int]((& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT count(*) FROM geo.road_segments WHERE source_code='osm_vias_geofabrik'" | Out-String).Trim())
  if ($roads -ne 6228) { throw "No se cargó el catálogo de vías en la base actualizada: $roads" }
  Write-Host 'Actualización 0.8.9 → 0.8.10: cuenta, ficha y coordenadas ficticias conservadas; 6228 vías cargadas.'
} finally {
  if ($process2 -and -not $process2.HasExited) { Stop-Process -Id $process2.Id -Force -ErrorAction SilentlyContinue }
  if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
  $pgctl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $pgctl) -and (Test-Path (Join-Path $data 'PG_VERSION'))) { & $pgctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object {
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
  }
}
