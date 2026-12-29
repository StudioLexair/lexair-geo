# Reproduce el bloqueo actual con un PID sin proceso, usando solo datos ficticios.
# No aplica ningún arreglo ni opera fuera de RUNNER_TEMP.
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
# PID positivo deliberadamente inexistente; comprobarlo antes de la prueba.
$absentPid = 2147483647
if (Get-CimInstance Win32_Process -Filter "ProcessId=$absentPid") {
  throw 'El PID seleccionado no está libre; prueba cancelada'
}
@("$absentPid", $data) | Set-Content -LiteralPath $pidFile -Encoding ascii
'NO BORRAR: datos exclusivamente ficticios' | Set-Content -LiteralPath $marker -Encoding ascii
$helper = Join-Path $env:GITHUB_WORKSPACE 'apps\flutter_client\windows\installer\cerrar-vigia.ps1'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$child = Start-Process -FilePath $ps -ArgumentList @(
  '-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',"`"$helper`"",
  '-InstallDir',"`"$install`"",'-DataDir',"`"$data`""
) -Wait -PassThru
if ($child.ExitCode -eq 0) { throw 'El comportamiento actual cambió: revisar la prueba y el arreglo' }
if (-not (Test-Path -LiteralPath $pidFile) -or -not (Test-Path -LiteralPath $marker)) {
  throw 'La prueba detectó que se modificaron los datos ficticios'
}
Write-Host 'Reproducción confirmada: el script bloquea un PID inexistente y conserva el marcador ficticio.'
