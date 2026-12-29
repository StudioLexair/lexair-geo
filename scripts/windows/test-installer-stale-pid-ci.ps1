# Solo runner Windows efímero: PID residual, PID reutilizado y proceso ajeno.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP -or -not $env:GITHUB_WORKSPACE) {
  throw 'Solo ejecutar en un runner CI efímero'
}
$root = Join-Path $env:RUNNER_TEMP 'vigia-pid-huerfano-ci'
$data = Join-Path $root 'datos-ficticios'
$install = Join-Path $root 'instalacion-ausente'
New-Item -ItemType Directory -Force $data | Out-Null
$pidFile = Join-Path $data 'postmaster.pid'
$marker = Join-Path $data 'marcador-ficticio.txt'
$absentPid = 2147483647
if (Get-CimInstance Win32_Process -Filter "ProcessId=$absentPid") {
  throw 'El PID seleccionado no está libre; prueba cancelada'
}
if (@(Get-CimInstance Win32_Process | Where-Object { $_.Name -in @('postgres.exe','lexair_geo.exe','node.exe') }).Count -gt 0) {
  throw 'El runner no está aislado: hay un proceso que impide probar el PID residual'
}
'NO BORRAR: datos exclusivamente ficticios' | Set-Content -LiteralPath $marker -Encoding ascii
$helper = Join-Path $env:GITHUB_WORKSPACE 'apps\flutter_client\windows\installer\cerrar-vigia.ps1'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$status = Join-Path $root 'resultado-helper.txt'
function Test-Helper([int]$expected) {
  Remove-Item -LiteralPath $status -Force -ErrorAction SilentlyContinue
  $child = Start-Process -FilePath $ps -ArgumentList @(
    '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',"`"$helper`"",
    '-InstallDir',"`"$install`"",'-DataDir',"`"$data`"",'-StatusFile',"`"$status`""
  ) -Wait -PassThru
  if ($child.ExitCode -ne $expected) { throw "Resultado de helper inesperado: $($child.ExitCode), se esperaba $expected" }
  if ($expected -eq 2 -and (-not (Test-Path -LiteralPath $status) -or (Get-Content -LiteralPath $status -Raw) -ne 'PID_RESIDUAL')) { throw 'Falta la marca de PID residual' }
  if ($expected -ne 2 -and (Test-Path -LiteralPath $status)) { throw 'Marca de PID residual inesperada' }
  if (-not (Test-Path -LiteralPath $pidFile) -or -not (Test-Path -LiteralPath $marker)) {
    throw 'El helper modificó los datos ficticios'
  }
}
# Sin proceso correspondiente, se informa al instalador sin tocar datos.
@("$absentPid", $data) | Set-Content -LiteralPath $pidFile -Encoding ascii
Test-Helper 2
# PID reutilizado por este proceso: nunca considerarlo residual ni detenerlo.
@("$PID", $data) | Set-Content -LiteralPath $pidFile -Encoding ascii
Test-Helper 1
# Aunque el PID esté libre, no aceptar un registro que apunte a otra carpeta.
@("$absentPid", (Join-Path $root 'otra-base')) | Set-Content -LiteralPath $pidFile -Encoding ascii
Test-Helper 1
# Servidor ajeno simulado por ping renombrado: debe seguir ejecutándose.
@("$absentPid", $data) | Set-Content -LiteralPath $pidFile -Encoding ascii
$fakePg = Join-Path $root 'postgres.exe'
Copy-Item (Join-Path $env:SystemRoot 'System32\PING.EXE') $fakePg
$other = Start-Process -FilePath $fakePg -ArgumentList @('127.0.0.1','-n','120') -PassThru -WindowStyle Hidden
try {
  if ($other.HasExited) { throw 'El proceso ajeno simulado no inició' }
  Test-Helper 1
  $other.Refresh()
  if ($other.HasExited) { throw 'El proceso ajeno simulado fue detenido' }
} finally {
  $other.Refresh()
  if (-not $other.HasExited) { Stop-Process -Id $other.Id -Force }
}
Write-Host 'PID residual, PID reutilizado, ruta distinta y proceso ajeno verificados con datos ficticios.'
