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
$secondApi = $null
$secondData = Join-Path $env:RUNNER_TEMP 'VigiaRestoreOtroClusterCI'
$globals = Join-Path $env:RUNNER_TEMP 'roles-solo-ficticios.sql'
$photoFile = Join-Path $env:RUNNER_TEMP 'foto-solo-ficticia.png'
$restoredPhoto = Join-Path $env:RUNNER_TEMP 'foto-restaurada-solo-ficticia.png'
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
  if ($env:CI_CROSS_CLUSTER -eq 'true') {
    # Imagen completamente sintética de un píxel; se guarda en la base.
    $photo = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Z9kAAAAASUVORK5CYII=')
    [IO.File]::WriteAllBytes($photoFile, $photo)
    Invoke-RestMethod -Method Put -ContentType 'image/png' -Headers $headers -InFile $photoFile ("http://127.0.0.1:3000/api/v1/persons/$($p.id)/photo") | Out-Null
  }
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
  if ($env:CI_CROSS_CLUSTER -eq 'true') {
    # Un clúster distinto en el mismo runner, NO otro equipo ni un respaldo de usuario.
    # Se incluye globals-only, sin contraseñas de roles: los secretos transferibles
    # y recuperación de DPAPI son problemas separados y siguen sin resolverse.
    $pgDumpAll = Join-Path $bin 'pg_dumpall.exe'
    & $pgDumpAll -h 127.0.0.1 -p 5433 -U lexair --globals-only --no-role-passwords --no-tablespaces -f $globals
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $globals)) { throw 'Falló el volcado de roles ficticios' }
    # El propietario lexair ya lo creó initdb en el clúster de destino.
    $globalsText = [IO.File]::ReadAllText($globals)
    $globalsText = [regex]::Replace($globalsText, '(?m)^CREATE ROLE lexair;\r?\n', '')
    [IO.File]::WriteAllText($globals, $globalsText, [Text.UTF8Encoding]::new($false))
    $initdb = Join-Path $bin 'initdb.exe'
    $initArgs = @('-D', ('"' + $secondData + '"'), '-U', 'lexair', '-A', 'trust', '-E', 'UTF8', '--locale=C')
    $init = Start-Process -FilePath $initdb -ArgumentList $initArgs -PassThru -WindowStyle Hidden
    if (-not $init.WaitForExit(120000)) { Stop-Process -Id $init.Id -Force; throw 'initdb aislado excedió el límite' }
    if ($init.ExitCode -ne 0) { throw 'No se creó el segundo clúster ficticio' }
    $ctl = Join-Path $bin 'pg_ctl.exe'
    $pgLog = Join-Path $env:RUNNER_TEMP 'postgres-restauracion-solo-ci.log'
    $startArgs = @('-D', ('"' + $secondData + '"'), '-l', ('"' + $pgLog + '"'), '-o', '"-p 55433 -h 127.0.0.1"', '-w', 'start')
    $startPg = Start-Process -FilePath $ctl -ArgumentList $startArgs -PassThru -WindowStyle Hidden
    if (-not $startPg.WaitForExit(90000)) { Stop-Process -Id $startPg.Id -Force; throw 'Inicio del segundo clúster excedió el límite' }
    if ($startPg.ExitCode -ne 0) { throw 'No se inició el segundo clúster ficticio' }
    & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55433 -U lexair -d postgres -f $globals | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se restauraron los roles ficticios' }
    & $createdb -h 127.0.0.1 -p 55433 -U lexair -T template0 lexair_geo
    if ($LASTEXITCODE -ne 0) { throw 'No se creó la base en el segundo clúster' }
    & $restore -h 127.0.0.1 -p 55433 -U lexair -d lexair_geo --no-owner --exit-on-error $backup
    if ($LASTEXITCODE -ne 0) { throw 'No se restauró la copia en otro clúster' }
    $other = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55433 -U lexair -d lexair_geo -tAc $query | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $src -ne $other) { throw 'Ficha, ubicación o membresías cambiaron en otro clúster' }
    $grants = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55433 -U lexair -d lexair_geo -tAc "SELECT pg_has_role('vigia_local_api','lexair_api','MEMBER') AND has_table_privilege('vigia_local_api','directory.persons','SELECT')" | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $grants -ne 't') { throw 'No se restauró el rol limitado o sus concesiones' }
    $otherAudit = [int]((& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55433 -U lexair -d lexair_geo -tAc 'SELECT count(*) FROM audit.audit_logs' | Out-String).Trim())
    if ($LASTEXITCODE -ne 0 -or $otherAudit -ne $audit) { throw 'La auditoría del segundo clúster difiere' }
    # API independiente, usando únicamente credenciales y datos sintéticos.
    $env:DATABASE_URL = 'postgres://vigia_local_api@127.0.0.1:55433/lexair_geo'
    $env:JWT_SECRET = 'jwt-solo-ficticio-para-ensayo-ci-2026-restore'
    $env:HOST = '127.0.0.1'; $env:PORT = '3005'; $env:NODE_ENV = 'production'
    $node = Join-Path $root 'servidor\node\node.exe'
    $apiEntry = Join-Path $root 'servidor\api\dist\index.js'
    $apiOut = Join-Path $env:RUNNER_TEMP 'vigia-api-restore-ci.out'
    $apiErr = Join-Path $env:RUNNER_TEMP 'vigia-api-restore-ci.err'
    $secondApi = Start-Process -FilePath $node -ArgumentList ('"' + $apiEntry + '"') -WorkingDirectory (Join-Path $root 'servidor') -RedirectStandardOutput $apiOut -RedirectStandardError $apiErr -PassThru -WindowStyle Hidden
    Remove-Item Env:DATABASE_URL,Env:JWT_SECRET,Env:HOST,Env:PORT,Env:NODE_ENV -ErrorAction SilentlyContinue
    $apiReady = $false
    for ($i=0; $i -lt 60; $i++) {
      Start-Sleep -Seconds 1
      try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3005/api/v1/health/live' | Out-Null; $apiReady=$true; break } catch {}
      if ($secondApi.HasExited) { throw 'El API de restauración terminó antes de arrancar' }
    }
    if (-not $apiReady) { throw 'El API del segundo clúster no inició' }
    $newLogin = @{username='ci-restore';password='Changed-Restore-4769';clientKind='windows'} | ConvertTo-Json
    $auth2 = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $newLogin 'http://127.0.0.1:3005/api/v1/auth/login'
    if (-not $auth2.token) { throw 'La cuenta restaurada no pudo iniciar sesión' }
    $headers2 = @{Authorization="Bearer $($auth2.token)"}
    $restoredPerson = Invoke-RestMethod -Headers $headers2 ("http://127.0.0.1:3005/api/v1/persons/$($p.id)")
    if ($restoredPerson.id -ne $p.id -or $restoredPerson.code -ne 'CI-COPIA-001') { throw 'La ficha no se pudo leer desde el API restaurado' }
    Invoke-WebRequest -Headers $headers2 -OutFile $restoredPhoto ("http://127.0.0.1:3005/api/v1/persons/$($p.id)/photo")
    if ((Get-FileHash -LiteralPath $restoredPhoto -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $photoFile -Algorithm SHA256).Hash) { throw 'La foto ficticia restaurada difiere' }
    Write-Host 'Segundo clúster ficticio: roles, ficha, ubicación, membresías, auditoría, inicio de sesión y foto comprobados.'
  }
  Write-Host 'Copia y restauración aisladas: identidad, ficha, ubicación, membresía y auditoría ficticias coinciden. La base origen no se reemplazó.'
} finally {
  Remove-Item Env:DATABASE_URL,Env:JWT_SECRET,Env:HOST,Env:PORT,Env:NODE_ENV -ErrorAction SilentlyContinue
  if ($secondApi -and -not $secondApi.HasExited) { Stop-Process -Id $secondApi.Id -Force -ErrorAction SilentlyContinue }
  $secondCtl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $secondCtl) -and (Test-Path (Join-Path $secondData 'postmaster.pid'))) { & $secondCtl -D $secondData -m fast -w stop 2>&1 | Out-Host }
  Remove-Item -LiteralPath $globals,$photoFile,$restoredPhoto -Force -ErrorAction SilentlyContinue
  if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  $ctl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $ctl) -and (Test-Path (Join-Path $data 'PG_VERSION'))) { & $ctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
}
