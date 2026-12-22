# Ensayo destructivo SOLO sobre bases sintéticas en runner efímero de GitHub.
# No es una herramienta de respaldo ni restauración para usuarios.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP -or -not $env:GITHUB_ACTIONS) { throw 'Solo runner CI efímero' }
$setup = Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*TodoEnUno-x64.exe' | Select-Object -First 1
if (-not $setup) { throw 'Falta instalador de prueba' }
$root = Join-Path $env:RUNNER_TEMP 'VigiaRestoreCI'
$localDir = Join-Path $env:LOCALAPPDATA 'VIGIA'
$data = Join-Path $localDir 'datos'
$backup = Join-Path $env:RUNNER_TEMP 'copia-solo-ficticia.dump'
$proc = $null
. (Join-Path $env:GITHUB_WORKSPACE 'scripts\windows\create-initial-account-ci.ps1')
try {
  $install = Start-Process -FilePath $setup.FullName -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=red',"/DIR=$root") -Wait -PassThru
  if ($install.ExitCode -ne 0) { throw "Falló la instalación: $($install.ExitCode)" }
  $app = Join-Path $root 'lexair_geo.exe'
  $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  $prefs = Join-Path (Join-Path $env:APPDATA $vi.CompanyName) $vi.ProductName
  New-Item -ItemType Directory -Force $prefs, $localDir | Out-Null
  '{"flutter.lexair.asistenteCompletado":true}' | Set-Content (Join-Path $prefs 'shared_preferences.json') -Encoding utf8NoBOM
  $proc = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  New-VigiaCiAccount $proc $localDir 'ci-restore' 'Temporary-Restore-8192'
  $ready = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ready=$true; break } catch {}
    if ($proc.HasExited) { throw 'La aplicación terminó antes de arrancar' }
  }
  if (-not $ready) { throw 'API de prueba no disponible' }
  $login = @{username='ci-restore';password='Temporary-Restore-8192';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login 'http://127.0.0.1:3000/api/v1/auth/login'
  $headers = @{Authorization="Bearer $($auth.token)"}
  $change = @{currentPassword='Temporary-Restore-8192';newPassword='Changed-Restore-4769'} | ConvertTo-Json
  Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $change 'http://127.0.0.1:3000/api/v1/auth/change-password' | Out-Null
  $person = @{code='CI-COPIA-001';givenNames='Copia';familyNames='Persona Ficticia';groups=@('B');dataSource='CI aislada';consentStatus='not_required';
    location=@{lat=22.4;lon=-79.95;coordSource='map_pick';precisionLevel='high';addressGranularity='street';addressText='Direccion ficticia'}} | ConvertTo-Json -Depth 5
  $p = Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $person 'http://127.0.0.1:3000/api/v1/persons'
  if (-not $p.id) { throw 'No se creó la ficha sintética' }
  $bin = Join-Path $root 'servidor\pg\bin'
  $dump = Join-Path $bin 'pg_dump.exe'
  $createdb = Join-Path $bin 'createdb.exe'
  $restore = Join-Path $bin 'pg_restore.exe'
  $psql = Join-Path $bin 'psql.exe'
  & $dump -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -Fc --no-owner -f $backup
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $backup)) { throw 'Fallo del volcado sintético' }
  & $restore --list $backup | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Volcado inválido' }
  & $createdb -h 127.0.0.1 -p 5433 -U lexair -T template0 vigia_restore_ci
  if ($LASTEXITCODE -ne 0) { throw 'Fallo al crear la base aislada' }
  & $restore -h 127.0.0.1 -p 5433 -U lexair -d vigia_restore_ci --no-owner --exit-on-error $backup
  if ($LASTEXITCODE -ne 0) { throw 'Fallo de restauración en base aislada' }
  $query = "SELECT concat_ws('|',p.id::text,p.code,p.given_names,p.family_names,st_y(l.geom::geometry)::text,st_x(l.geom::geometry)::text,(SELECT count(*) FROM directory.person_memberships m WHERE m.person_id=p.id)::text) FROM directory.persons p JOIN geo.person_locations l ON l.person_id=p.id WHERE p.code='CI-COPIA-001'"
  $src = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc $query | Out-String).Trim()
  if ($LASTEXITCODE -ne 0) { throw 'Fallo al consultar la fuente' }
  $dest = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d vigia_restore_ci -tAc $query | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or -not $dest -or $src -ne $dest -or -not $dest.StartsWith($p.id)) { throw 'La copia no coincide con la ficha, ubicación o membresías de origen' }
  $users = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d vigia_restore_ci -tAc "SELECT count(*) FROM identity.users WHERE username='ci-restore'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $users -ne '1') { throw 'No se restauró la cuenta sintética' }
  $audit = [int]((& $psql -h 127.0.0.1 -p 5433 -U lexair -d vigia_restore_ci -tAc 'SELECT count(*) FROM audit.audit_logs' | Out-String).Trim())
  if ($LASTEXITCODE -ne 0 -or $audit -lt 1) { throw 'No se restauraron entradas de auditoría' }
  Write-Host 'Copia y restauración aisladas: identidad, ficha, ubicación, membresía y auditoría ficticias coinciden. La base origen no se reemplazó.'
} finally {
  if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  $ctl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $ctl) -and (Test-Path (Join-Path $data 'PG_VERSION'))) { & $ctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
}
