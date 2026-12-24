# Ensayo experimental y destructivo EXCLUSIVAMENTE sobre un runner efímero.
# No es una herramienta de migración para usuarios ni se ejecuta en el producto.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ($env:CI -ne 'true' -or $env:GITHUB_ACTIONS -ne 'true' -or -not $env:RUNNER_TEMP) { throw 'Solo runner CI efímero' }
$root = Join-Path $env:RUNNER_TEMP 'VigiaScramCI'
$localDir = Join-Path $env:LOCALAPPDATA 'VIGIA'
$data = Join-Path $localDir 'datos'
$setup = Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*TodoEnUno-x64.exe' | Select-Object -First 1
if (-not $setup) { throw 'Falta instalador de prueba' }
$protectedFile = Join-Path $env:RUNNER_TEMP 'vigia-scram-ci.dpapi'
$dumpFile = Join-Path $env:RUNNER_TEMP 'vigia-scram-ci.dump'
$process = $null
$freshData = Join-Path $env:RUNNER_TEMP 'vigia-scram-cluster-ficticio'
$freshJob = $null
$pwDir = Join-Path $env:RUNNER_TEMP 'vigia-initdb-solo-ci'
. (Join-Path $env:GITHUB_WORKSPACE 'scripts\windows\create-initial-account-ci.ps1')
try {
  $install = Start-Process -FilePath $setup.FullName -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=red',"/DIR=$root") -Wait -PassThru
  if ($install.ExitCode -ne 0) { throw 'Falló la instalación aislada' }
  $app = Join-Path $root 'lexair_geo.exe'
  $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($app)
  $prefs = Join-Path (Join-Path $env:APPDATA $vi.CompanyName) $vi.ProductName
  New-Item -ItemType Directory -Force $prefs,$localDir | Out-Null
  '{"flutter.lexair.asistenteCompletado":true}' | Set-Content (Join-Path $prefs 'shared_preferences.json') -Encoding utf8NoBOM
  $process = Start-Process -FilePath $app -WorkingDirectory $root -PassThru
  New-VigiaCiAccount $process $localDir 'ci-scram' 'Temporary-Scram-8192'
  $ready = $false
  for ($i=0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try { Invoke-RestMethod -TimeoutSec 2 'http://127.0.0.1:3000/api/v1/health/live' | Out-Null; $ready=$true; break } catch {}
    if ($process.HasExited) { throw 'La aplicación terminó antes de arrancar' }
  }
  if (-not $ready) { throw 'API ficticia no disponible' }
  $login = @{username='ci-scram';password='Temporary-Scram-8192';clientKind='windows'} | ConvertTo-Json
  $auth = Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $login 'http://127.0.0.1:3000/api/v1/auth/login'
  $headers = @{Authorization="Bearer $($auth.token)"}
  $change = @{currentPassword='Temporary-Scram-8192';newPassword='Changed-Scram-4769'} | ConvertTo-Json
  Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $change 'http://127.0.0.1:3000/api/v1/auth/change-password' | Out-Null
  $body = @{code='CI-SCRAM-001';givenNames='Ejemplo';familyNames='Scram Ficticio';groups=@('B');dataSource='Prueba CI';consentStatus='not_required';
    location=@{lat=22.4;lon=-79.95;coordSource='map_pick';precisionLevel='high';addressGranularity='street';addressText='Calle ficticia'}} | ConvertTo-Json -Depth 5
  $person = Invoke-RestMethod -Method Post -ContentType 'application/json' -Headers $headers -Body $body 'http://127.0.0.1:3000/api/v1/persons'
  if (-not $person.id) { throw 'No se creó la ficha ficticia' }
  Stop-Process -Id $process.Id -Force; $process.WaitForExit()
  $bin = Join-Path $root 'servidor\pg\bin'
  $psql = Join-Path $bin 'psql.exe'
  $ctl = Join-Path $bin 'pg_ctl.exe'
  $dump = Join-Path $bin 'pg_dump.exe'
  $createdb = Join-Path $bin 'createdb.exe'
  $restore = Join-Path $bin 'pg_restore.exe'

  Write-Host 'Paso 1: base y ficha ficticias creadas.'
  # Secretos sintéticos: DPAPI CurrentUser cifra los bytes antes de persistirlos.
  Add-Type -AssemblyName System.Security.Cryptography.ProtectedData
  $owner = [Convert]::ToBase64String([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
  $api = [Convert]::ToBase64String([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
  $bytes = [Text.Encoding]::UTF8.GetBytes((@{owner=$owner;api=$api} | ConvertTo-Json -Compress))
  $encrypted = [System.Security.Cryptography.ProtectedData]::Protect($bytes,$null,[System.Security.Cryptography.DataProtectionScope]::CurrentUser)
  [IO.File]::WriteAllBytes($protectedFile,$encrypted)
  $recovered = [Text.Encoding]::UTF8.GetString([System.Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($protectedFile),$null,[System.Security.Cryptography.DataProtectionScope]::CurrentUser)) | ConvertFrom-Json
  if ($recovered.owner -ne $owner -or $recovered.api -ne $api) { throw 'No se recuperaron los secretos de prueba' }
  if ([Text.Encoding]::UTF8.GetString($encrypted).Contains($owner)) { throw 'El archivo protegido contiene el secreto en claro' }

  Write-Host 'Paso 2: secretos DPAPI protegidos y recuperados.'
  # Las contraseñas sintéticas pasan por stdin, nunca como argumento de psql.
  @('SET log_statement = none;', 'SET log_min_duration_statement = -1;', "SET password_encryption = 'scram-sha-256';", "ALTER ROLE lexair PASSWORD '$owner';") |
    & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -f - | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar el propietario ficticio' }
  # Se comprueba el estado intermedio previo a cambiar pg_hba: la base aún abre.
  $before = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT count(*) FROM directory.persons WHERE code='CI-SCRAM-001'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $before -ne '1') { throw 'Estado intermedio de prueba inaccesible' }
  @('SET log_statement = none;', 'SET log_min_duration_statement = -1;', "SET password_encryption = 'scram-sha-256';", "ALTER ROLE vigia_local_api PASSWORD '$api';") |
    & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -f - | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar el rol limitado ficticio' }
  $hashes = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d postgres -tAc "SELECT count(*) FROM pg_authid WHERE rolname IN ('lexair','vigia_local_api') AND rolpassword LIKE 'SCRAM-SHA-256`$%'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $hashes -ne '2') { throw 'Los roles no quedaron con verificadores SCRAM' }
  Write-Host 'Paso 3: roles ficticios configurados con SCRAM.'
  $hba = Join-Path $data 'pg_hba.conf'
  $originalHba = [IO.File]::ReadAllBytes($hba)
  [IO.File]::WriteAllText($hba,"host all all 127.0.0.1/32 scram-sha-256`nhost all all ::1/128 scram-sha-256`n",[Text.UTF8Encoding]::new($false))
  & $ctl -D $data reload | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo recargar autenticación' }
  Start-Sleep -Seconds 3
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  $null = & $psql -X -w -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc 'SELECT 1' 2>&1
  if ($LASTEXITCODE -eq 0) { throw 'La base aceptó conexión sin contraseña' }
  $env:PGPASSWORD = 'contraseña-ci-incorrecta'
  $null = & $psql -X -w -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc 'SELECT 1' 2>&1
  if ($LASTEXITCODE -eq 0) { throw 'La base aceptó una contraseña incorrecta' }
  $env:PGPASSWORD = $recovered.owner
  $secured = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT count(*) FROM directory.persons WHERE code='CI-SCRAM-001'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $secured -ne '1') { throw 'El propietario no pudo leer la ficha ficticia' }
  $env:PGPASSWORD = $recovered.api
  $limited = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U vigia_local_api -d lexair_geo -tAc "SELECT count(*) FROM directory.persons WHERE code='CI-SCRAM-001'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $limited -ne '1') { throw 'El rol limitado no pudo leer la ficha ficticia' }
  $null = & $psql -X -w -h 127.0.0.1 -p 5433 -U vigia_local_api -d lexair_geo -c 'CREATE SCHEMA prueba_denegada' 2>&1
  if ($LASTEXITCODE -eq 0) { throw 'El rol limitado pudo crear un esquema' }

  Write-Host 'Paso 4: autenticación y permisos SCRAM verificados.'
  # Reinicio, volcado y restauración en otra base del mismo clúster ficticio.
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  & $ctl -D $data -m fast -w stop | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo detener la base ficticia' }
  # PostgreSQL puede heredar tuberías del runner. Esperar al proceso pg_ctl,
  # no a que se cierren las salidas heredadas por el servidor de larga vida.
  $pgLog = Join-Path $localDir 'logs\postgresql.log'
  $startArgs = @('-D', ('"' + $data + '"'), '-l', ('"' + $pgLog + '"'), '-o', '"-p 5433"', '-w', 'start')
  $startPg = Start-Process -FilePath $ctl -ArgumentList $startArgs -PassThru -WindowStyle Hidden
  if (-not $startPg.WaitForExit(90000)) { Stop-Process -Id $startPg.Id -Force; throw 'El reinicio de PostgreSQL excedió el límite' }
  if ($startPg.ExitCode -ne 0) { throw 'No se pudo iniciar la base ficticia tras detenerla' }
  Write-Host 'Paso 5: PostgreSQL reiniciado con SCRAM.'
  $env:PGPASSWORD = $recovered.owner
  & $dump -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -Fc --no-owner -f $dumpFile
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la copia ficticia' }
  & $createdb -h 127.0.0.1 -p 5433 -U lexair -T template0 vigia_scram_restore_ci
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la base aislada de restauración' }
  & $restore -h 127.0.0.1 -p 5433 -U lexair -d vigia_scram_restore_ci --no-owner --exit-on-error $dumpFile
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo restaurar la copia ficticia' }
  $restored = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d vigia_scram_restore_ci -tAc "SELECT concat(p.id, '|', ST_Y(l.geom::geometry), '|', ST_X(l.geom::geometry)) FROM directory.persons p JOIN geo.person_locations l ON l.person_id=p.id WHERE p.code='CI-SCRAM-001'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or -not $restored.StartsWith("$($person.id)|22.4|-79.95")) { throw 'Ficha o ubicación restauradas no coinciden' }

  Write-Host 'Paso 6: copia ficticia restaurada y verificada.'
  # Solo para ensayar reversión: restaurar HBA anterior y comprobar el dato.
  [IO.File]::WriteAllBytes($hba,$originalHba)
  & $ctl -D $data reload | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo revertir pg_hba de prueba' }
  Start-Sleep -Seconds 3
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  $afterRollback = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U lexair -d lexair_geo -tAc "SELECT count(*) FROM directory.persons WHERE code='CI-SCRAM-001'" | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $afterRollback -ne '1') { throw 'No se pudo comprobar la reversión ficticia' }
  # En Windows initdb -W no terminó al enviarle la clave por una tubería.
  # Solo en CI se ensaya --pwfile dentro de una carpeta NTFS restringida al
  # usuario actual; el archivo y la contraseña son exclusivamente ficticios.
  $initdb = Join-Path $bin 'initdb.exe'
  New-Item -ItemType Directory -Path $pwDir -ErrorAction Stop | Out-Null
  $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
  $acl = [System.Security.AccessControl.DirectorySecurity]::new()
  $acl.SetOwner($sid)
  $acl.SetAccessRuleProtection($true,$false)
  $inherit = [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
  $rule = [System.Security.AccessControl.FileSystemAccessRule]::new($sid, [System.Security.AccessControl.FileSystemRights]::FullControl, $inherit, [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow)
  $acl.AddAccessRule($rule)
  Set-Acl -LiteralPath $pwDir -AclObject $acl
  $effectiveAcl = Get-Acl -LiteralPath $pwDir
  if (-not $effectiveAcl.AreAccessRulesProtected -or @($effectiveAcl.Access | Where-Object { $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -ne $sid }).Count -ne 0) { throw 'ACL de prueba inesperada' }
  $pwFile = Join-Path $pwDir 'clave-ficticia.tmp'
  [IO.File]::WriteAllText($pwFile, $recovered.owner + "`n", [Text.UTF8Encoding]::new($false))
  $initArgs = @('-D', ('"' + $freshData + '"'), '-U', 'lexair', '-A', 'scram-sha-256', '-E', 'UTF8', '--locale=C', ('--pwfile="' + $pwFile + '"'))
  $initProc = Start-Process -FilePath $initdb -ArgumentList $initArgs -PassThru -WindowStyle Hidden
  if (-not $initProc.WaitForExit(120000)) { Stop-Process -Id $initProc.Id -Force; throw 'initdb SCRAM excedió el límite' }
  if ($initProc.ExitCode -ne 0) { throw 'Falló initdb SCRAM con archivo temporal restringido' }
  Remove-Item -LiteralPath $pwFile -Force
  $freshLog = Join-Path $env:RUNNER_TEMP 'vigia-pg-fresh-ci.log'
  $freshArgs = @('-D', ('"' + $freshData + '"'), '-l', ('"' + $freshLog + '"'), '-o', '"-p 55433 -h 127.0.0.1"', '-w', 'start')
  $freshPg = Start-Process -FilePath $ctl -ArgumentList $freshArgs -PassThru -WindowStyle Hidden
  if (-not $freshPg.WaitForExit(90000)) { Stop-Process -Id $freshPg.Id -Force; throw 'El clúster nuevo no arrancó' }
  if ($freshPg.ExitCode -ne 0) { throw 'Falló el arranque del clúster nuevo' }
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  $null = & $psql -X -w -h 127.0.0.1 -p 55433 -U lexair -d postgres -tAc 'SELECT 1' 2>&1
  if ($LASTEXITCODE -eq 0) { throw 'El clúster nuevo aceptó acceso sin clave' }
  $env:PGPASSWORD = $recovered.owner
  $freshResult = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 55433 -U lexair -d postgres -tAc 'SELECT 1' | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $freshResult -ne '1') { throw 'No se pudo acceder al clúster nuevo con su clave' }
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  & $ctl -D $freshData -m fast -w stop | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo detener el clúster ficticio nuevo' }
  Write-Host 'Ensayo aislado: DPAPI, transición SCRAM, reinicio, copia, reversión y creación de clúster SCRAM nuevo.'
} finally {
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  if ($freshJob) { Stop-Job $freshJob -ErrorAction SilentlyContinue; Remove-Job $freshJob -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $pwDir -Recurse -Force -ErrorAction SilentlyContinue
  if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
  $ctl = Join-Path $root 'servidor\pg\bin\pg_ctl.exe'
  if ((Test-Path $ctl) -and (Test-Path (Join-Path $freshData 'postmaster.pid'))) { & $ctl -D $freshData -m fast -w stop 2>&1 | Out-Host }
  if ((Test-Path $ctl) -and (Test-Path (Join-Path $data 'PG_VERSION'))) { & $ctl -D $data -m fast -w stop 2>&1 | Out-Host }
  $node = Join-Path $root 'servidor\node\node.exe'
  Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $protectedFile,$dumpFile -Force -ErrorAction SilentlyContinue
}
