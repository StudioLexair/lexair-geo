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
  $headers = @{Authorization="Bearer $($auth.token)"}
  $change = @{currentPassword='Temporary-CI-8192';newPassword='Changed-CI-4769'} | ConvertTo-Json
  Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $change 'http://127.0.0.1:3001/api/v1/auth/change-password' | Out-Null
  $person = @{code='PRUEBA-ROL-LOCAL';givenNames='Ejemplo';familyNames='Rol Ficticio';groups=@('B');dataSource='Prueba CI';consentStatus='not_required';
    location=@{lat=22.4;lon=-79.95;coordSource='map_pick';precisionLevel='high';addressGranularity='street';addressText='Calle ficticia'}} | ConvertTo-Json -Depth 5
  $created = Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $person 'http://127.0.0.1:3001/api/v1/persons'
  if (-not $created.id) { throw 'El API no pudo crear la ficha ficticia con el rol limitado' }
  # Importación XLSX de datos totalmente ficticios mediante el API empaquetado.
  $xlsx = Join-Path $env:GITHUB_WORKSPACE 'services\api\tests\fixtures\personas-ficticias.xlsx'
  $converted = Invoke-RestMethod -Method Post -ContentType 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' -Headers $headers -InFile $xlsx 'http://127.0.0.1:3001/api/v1/imports/spreadsheet-preview'
  if ($converted.total -ne 2 -or $converted.sheet -ne 'Personas') { throw 'Conversión XLSX no coincide' }
  $validateXlsx = Invoke-RestMethod -Method Post -ContentType 'text/csv; charset=utf-8' -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($converted.csv)) 'http://127.0.0.1:3001/api/v1/imports/persons?group=A&dryRun=true&filename=prueba-ficticia.xlsx'
  if ($validateXlsx.okRows -ne 2) { throw 'Validación XLSX no produjo dos filas válidas' }
  $importXlsx = Invoke-RestMethod -Method Post -ContentType 'text/csv; charset=utf-8' -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($converted.csv)) 'http://127.0.0.1:3001/api/v1/imports/persons?group=A&dryRun=false&filename=prueba-ficticia.xlsx'
  if ($importXlsx.okRows -ne 2) { throw 'Importación XLSX ficticia falló' }
  if ($env:CI_TEST_EXTRA_FORMATS -eq 'true') {
    # Conversión e importación de documentos sintéticos en el API del instalador.
    $formats = @(
      @{ ext='docx'; type='application/vnd.openxmlformats-officedocument.wordprocessingml.document'; endpoint='word-preview'; prefix='DOC-' },
      @{ ext='xls'; type='application/vnd.ms-excel'; endpoint='xls-preview'; prefix='XLS-' },
      @{ ext='pdf'; type='application/pdf'; endpoint='pdf-preview'; prefix='PDF-' }
    )
    foreach ($format in $formats) {
      $file = Join-Path $env:GITHUB_WORKSPACE ("services\api\tests\fixtures\personas-ficticias." + $format.ext)
      $uri = "http://127.0.0.1:3001/api/v1/imports/" + $format.endpoint
      $preview = Invoke-RestMethod -Method Post -ContentType $format.type -Headers $headers -InFile $file $uri
      if ($preview.total -ne 2 -or -not $preview.sample[1][0].StartsWith($format.prefix)) { throw "Conversión inesperada: $($format.ext)" }
      if ($format.ext -eq 'pdf' -and @($preview.allRows).Count -ne 3) { throw 'Faltan filas para revisión de PDF' }
      $base = 'http://127.0.0.1:3001/api/v1/imports/persons?group=A&filename=ficticio.' + $format.ext
      $bodyCsv = [System.Text.Encoding]::UTF8.GetBytes($preview.csv)
      $validation = Invoke-RestMethod -Method Post -ContentType 'text/csv; charset=utf-8' -Headers $headers -Body $bodyCsv ($base + '&dryRun=true')
      if ($validation.okRows -ne 2) { throw "Validación inesperada: $($format.ext)" }
      $import = Invoke-RestMethod -Method Post -ContentType 'text/csv; charset=utf-8' -Headers $headers -Body $bodyCsv ($base + '&dryRun=false')
      if ($import.okRows -ne 2) { throw "Importación falló: $($format.ext)" }
      Write-Host ("Conversión, validación e importación de dos filas ficticias: " + $format.ext)
    }
  }
  # Confirma el usuario real del pool, no solo que el rol exista.
  $psql = Join-Path $root 'servidor\pg\bin\psql.exe'
  $roleSql = "SELECT CASE WHEN NOT r.rolsuper AND NOT r.rolcreatedb AND NOT r.rolcreaterole AND NOT r.rolreplication AND NOT r.rolbypassrls AND pg_has_role(r.rolname, 'lexair_api', 'MEMBER') AND NOT has_schema_privilege(r.rolname, 'directory', 'CREATE') AND NOT has_table_privilege(r.rolname, 'audit.person_merge_evidence', 'SELECT') THEN 'ok' ELSE 'bad' END FROM pg_roles r WHERE r.rolname='vigia_local_api'"
  $roleCheck = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc $roleSql | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $roleCheck -ne 'ok') { throw 'El rol de API tiene privilegios inesperados' }
  $sessionSql = "SELECT count(*) FROM pg_stat_activity WHERE datname='lexair_geo' AND application_name='lexair-geo-api' AND usename='vigia_local_api'"
  $sessions = [int]((& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc $sessionSql | Out-String).Trim())
  if ($LASTEXITCODE -ne 0 -or $sessions -lt 1) { throw 'El pool de API no utiliza el rol limitado' }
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
  # Fuerza un rol preexistente inseguro SOLO en esta base ficticia: el
  # siguiente arranque debe rechazarlo en vez de usarlo o repararlo en silencio.
  & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -c 'ALTER ROLE vigia_local_api SUPERUSER' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar la prueba de rol inseguro' }
  Clear-Content -LiteralPath $startupLog
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  $refused = $false
  for ($i=0; $i -lt 75; $i++) {
    Start-Sleep -Seconds 2
    if ((Test-Path $startupLog) -and (Select-String -Path $startupLog -Quiet -SimpleMatch 'El rol local existente tiene atributos incompatibles')) { $refused=$true; break }
    if ($process.HasExited) { break }
  }
  if (-not $refused) { throw 'No se rechazó el rol preexistente con privilegios excesivos' }
  if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force; $process.WaitForExit() }
  & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -c 'ALTER ROLE vigia_local_api NOSUPERUSER' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo restaurar el rol de prueba' }
  Clear-Content -LiteralPath $startupLog
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  $reopened = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    if ((Test-Path $startupLog) -and (Select-String -Path $startupLog -Quiet -SimpleMatch 'Servidor integrado listo en http://127.0.0.1:3001')) { $reopened=$true; break }
    if ($process.HasExited) { break }
  }
  if (-not $reopened) { throw 'No se pudo volver a abrir con el rol corregido' }
  $loginAgain = @{username='ci-operator';password='Changed-CI-4769';clientKind='windows'} | ConvertTo-Json
  $authAgain = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $loginAgain 'http://127.0.0.1:3001/api/v1/auth/login'
  $found = Invoke-RestMethod -Headers @{Authorization="Bearer $($authAgain.token)"} 'http://127.0.0.1:3001/api/v1/persons?q=PRUEBA-ROL-LOCAL'
  if (@($found.items | Where-Object { $_.id -eq $created.id }).Count -ne 1) { throw 'No se conservó la ficha ficticia al reabrir' }
  Write-Host 'Puerto ajeno rechazado; rol limitado verificado; rol inseguro rechazado; reapertura y ficha ficticia comprobadas.'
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
