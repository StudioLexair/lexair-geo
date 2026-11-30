# SOLO GitHub Actions Windows efímero: actualiza el instalador publicado v0.7.0
# y comprueba datos geográficos, cuenta, contraseña, migraciones y mapa.
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP 'VigiaActualizacion070'
$old = Join-Path $env:RUNNER_TEMP 'Vigia-0.7.0-Servidor-publicado.exe'
$new = (Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*Servidor-x64.exe' | Select-Object -First 1).FullName
$zip = (Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*portable.zip' | Select-Object -First 1).FullName
if (-not $new -or -not $zip) { throw 'Faltan instalador y ZIP del candidato' }
$local = Join-Path $env:LOCALAPPDATA 'VIGIA'
if (Test-Path $local) { throw 'El perfil de prueba no está vacío: no se tocarán datos existentes' }
$oldpath = $env:PATH
$oldMig = $env:MIGRATIONS_DIR
$process = $null
$pgctl = $null
$data = Join-Path $local 'datos'
try {
  # Descarga autenticada de la release real. La suma fija proviene de los
  # metadatos de GitHub de ese activo publicado, no del candidato.
  gh release download v0.7.0 --repo StudioLexair/lexair-geo --pattern 'Vigia-0.7.0-Servidor-x64.exe' --output $old
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo descargar el instalador publicado' }
  if ((Get-FileHash $old -Algorithm SHA256).Hash.ToLower() -ne '7c722d7ee8c8f1872a8375052a08a9f6b4b94d71ef91e525bec0b1689176b04d') { throw 'SHA-256 del instalador v0.7.0 inesperado' }
  $oldInstall = Start-Process -FilePath $old -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=local',"/DIR=$root") -PassThru
  if (-not $oldInstall.WaitForExit(360000)) { Stop-Process -Id $oldInstall.Id -Force; throw 'Instalador publicado no terminó' }
  if ($oldInstall.ExitCode -ne 0) { throw "Instalador publicado falló: $($oldInstall.ExitCode)" }
  $app = Join-Path $root 'lexair_geo.exe'
  $pgBin = Join-Path $root 'servidor\pg\bin'
  $pgctl = Join-Path $pgBin 'pg_ctl.exe'
  $psql = Join-Path $pgBin 'psql.exe'
  $oldExeHash = (Get-FileHash $app -Algorithm SHA256).Hash
  # La release conocida carece de estas tres dependencias. Se añaden SOLO al
  # runner de prueba desde el candidato para poder construir un estado legado.
  # Además, la release no pasa MIGRATIONS_DIR; se aporta solo al proceso de CI.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
  try {
    foreach ($dll in @('libbrotlidec.dll','libbrotlicommon.dll','libnghttp2-14.dll')) {
      $entry = $archive.Entries | Where-Object { $_.FullName.Replace('\','/') -eq "servidor/pg/bin/$dll" } | Select-Object -First 1
      if (-not $entry) { throw "Falta $dll en el candidato" }
      [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $pgBin $dll), $true)
    }
  } finally { $archive.Dispose() }
  $env:PATH = "$pgBin;$env:SystemRoot\System32;$env:SystemRoot"
  # El instalador publicado no incluyó ninguna migración; se usa la fuente
  # exacta de la etiqueta v0.7.0 en el runner, nunca una instalación real.
  $env:MIGRATIONS_DIR = Join-Path $env:GITHUB_WORKSPACE '.vigia-release-src\database\migrations'
  if (-not (Test-Path (Join-Path $env:MIGRATIONS_DIR '0001_extensions_and_schemas.sql'))) { throw 'No se encontró la fuente exacta de las migraciones v0.7.0' }
  $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  $prefs = Join-Path (Join-Path $env:APPDATA $vi.CompanyName) $vi.ProductName
  New-Item -ItemType Directory -Force $prefs, $local | Out-Null
  '{"flutter.lexair.asistenteCompletado":true}' | Set-Content (Join-Path $prefs 'shared_preferences.json') -Encoding utf8NoBOM
  '{"usuarioAdmin":"upgrade-ci","claveAdmin":"ClaveAntigua-CI-8899"}' | Set-Content (Join-Path $local 'servidor-local.json') -Encoding utf8NoBOM
  Write-Host 'Iniciando release real con las dependencias y ruta de migraciones reparadas SOLO para la prueba.'
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  $ok = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ok = $true; break } catch {}
    if ($process.HasExited) { throw 'La aplicación publicada terminó durante el arranque' }
  }
  if (-not $ok) {
    Write-Host 'Diagnóstico de esquema de la versión publicada:'
    & $psql -h 127.0.0.1 -p 5433 -U lexair -d postgres -tAc "SELECT datname FROM pg_database WHERE datname='lexair_geo'" 2>&1 | Out-Host
    & $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT to_regclass('public.schema_migrations'), to_regclass('identity.users')" 2>&1 | Out-Host
    throw 'No arrancó la API publicada con las reparaciones de prueba'
  }
  $login = @{username='upgrade-ci';password='ClaveAntigua-CI-8899';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login 'http://127.0.0.1:3000/api/v1/auth/login'
  if (-not $auth.token) { throw 'No se pudo entrar a la versión publicada' }
  $change = @{currentPassword='ClaveAntigua-CI-8899';newPassword='ClaveNueva-CI-7634'} | ConvertTo-Json
  Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers @{Authorization="Bearer $($auth.token)"} -Body $change 'http://127.0.0.1:3000/api/v1/auth/change-password' | Out-Null
  # Un registro sintético con ubicación geográfica, creado antes de actualizar.
  $fixture = @'
INSERT INTO directory.persons (code,given_names,family_names,is_synthetic,data_source)
VALUES ('PRUEBA-CI-070','Ejemplo','Migracion',true,'prueba ficticia');
INSERT INTO geo.person_locations (person_id,geom,coord_source,address_text)
SELECT id,ST_SetSRID(ST_MakePoint(-79.966,22.406),4326)::geography,'synthetic','Direccion ficticia'
FROM directory.persons WHERE code='PRUEBA-CI-070';
'@
  & $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -v ON_ERROR_STOP=1 -c $fixture | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'No se creó el registro ficticio legado' }
  $query = "SELECT p.code || '|' || p.given_names || '|' || p.family_names || '|' || p.is_synthetic::text || '|' || l.address_text || '|' || ST_AsText(l.geom::geometry) FROM directory.persons p JOIN geo.person_locations l ON l.person_id=p.id WHERE p.code='PRUEBA-CI-070'"
  $before = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc $query | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $before -notmatch 'PRUEBA-CI-070\|Ejemplo\|Migracion\|true') { throw 'No se pudo leer el registro anterior' }
  $migrations = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT string_agg(filename || ':' || sha256, ',' ORDER BY filename) FROM public.schema_migrations" | Out-String).Trim()
  if (-not $migrations) { throw 'No hay migraciones registradas antes de actualizar' }
  $dump = Join-Path $env:RUNNER_TEMP 'vigia-upgrade-respaldo-ficticio.dump'
  & (Join-Path $pgBin 'pg_dump.exe') -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -Fc -f $dump
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $dump)) { throw 'No se pudo respaldar la base ficticia previa' }
  Write-Host 'Release v0.7.0: cuenta, contraseña modificada, datos espaciales ficticios y respaldo preparados.'
  Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
  $process = $null
  & $pgctl -D $data -m fast -w stop | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'No se detuvo PostgreSQL antes de actualizar' }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  $env:MIGRATIONS_DIR = $oldMig
  $updateLog = Join-Path $env:RUNNER_TEMP 'vigia-update-070.log'
  $installer = Start-Process -FilePath $new -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=local',"/DIR=$root","/LOG=$updateLog") -PassThru
  if (-not $installer.WaitForExit(360000)) { Stop-Process -Id $installer.Id -Force; throw 'La actualización no terminó' }
  if ($installer.ExitCode -ne 0) { throw "Actualización falló: $($installer.ExitCode)" }
  if ((Get-FileHash $app -Algorithm SHA256).Hash -eq $oldExeHash) { throw 'La actualización no sustituyó el ejecutable anterior' }
  if (-not (Test-Path (Join-Path $data 'PG_VERSION'))) { throw 'La actualización eliminó la base anterior' }
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  $ok = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ok = $true; break } catch {}
    if ($process.HasExited) { throw 'El candidato terminó tras actualizar' }
  }
  if (-not $ok) { throw 'El candidato no arrancó tras actualizar' }
  $login = @{username='upgrade-ci';password='ClaveNueva-CI-7634';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login 'http://127.0.0.1:3000/api/v1/auth/login'
  if (-not $auth.token) { throw 'No sobrevivió la cuenta o la contraseña cambiada' }
  $after = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc $query | Out-String).Trim()
  if ($after -ne $before) { throw 'El registro o su ubicación cambió al actualizar' }
  $afterMigrations = (& $psql -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT string_agg(filename || ':' || sha256, ',' ORDER BY filename) FROM public.schema_migrations" | Out-String).Trim()
  if ($afterMigrations -ne $migrations) { throw 'Los hashes de migraciones anteriores cambiaron' }
  $config = Join-Path $local 'servidor-local.json'
  if ((Test-Path $config) -and ((Get-Content $config -Raw) -match 'claveAdmin|ClaveAntigua-CI-8899')) { throw 'No se retiró la clave antigua del fichero de configuración' }
  $styles = Invoke-RestMethod -Headers @{Authorization="Bearer $($auth.token)"} 'http://127.0.0.1:3000/api/v1/maps/styles'
  if (-not $styles.installed -or $styles.isSynthetic -ne $false) { throw 'No se detectó el mapa incluido tras actualizar' }
  $tile = Invoke-WebRequest 'http://127.0.0.1:3000/tiles/standard/10/284/446.png'
  if ($tile.StatusCode -ne 200 -or $tile.Headers['Content-Type'] -notmatch 'image/png') { throw 'No se pudo abrir el mapa después de actualizar' }
  Write-Host 'Actualización real v0.7.0 -> candidato: cuenta, contraseña, ficha, ubicación, migraciones y mapa conservados.'
} finally {
  try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    if ($process -and -not $process.HasExited) {
      Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class VigiaUpgradeWindow {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
'@
      $process.Refresh()
      if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
        [VigiaUpgradeWindow]::ShowWindow($process.MainWindowHandle, 3) | Out-Null
        [VigiaUpgradeWindow]::SetForegroundWindow($process.MainWindowHandle) | Out-Null
        Start-Sleep -Seconds 3
      }
    }
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bitmap = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $bitmap.Save((Join-Path $env:RUNNER_TEMP 'vigia-update-070.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose(); $bitmap.Dispose()
  } catch { Write-Host "Captura de actualización no disponible: $_" }
  if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
  if ($pgctl -and (Test-Path $pgctl) -and (Test-Path (Join-Path $data 'postmaster.pid'))) { & $pgctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  $log = Join-Path $local 'logs\arranque.log'
  if (Test-Path $log) { Write-Host 'Arranque del candidato:'; Get-Content $log -Tail 80 }
  $pglog = Join-Path $local 'logs\postgresql.log'
  if (Test-Path $pglog) { Write-Host 'PostgreSQL:'; Get-Content $pglog -Tail 60 }
  $env:PATH = $oldpath
  $env:MIGRATIONS_DIR = $oldMig
}
