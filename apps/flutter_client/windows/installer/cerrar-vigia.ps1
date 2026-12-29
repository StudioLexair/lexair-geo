# Cierre limitado a la instalación seleccionada. No borra datos.
param(
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$DataDir,
  [string]$StatusFile = ''
)
$ErrorActionPreference = 'Stop'
try {
  $install = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
  $data = [IO.Path]::GetFullPath($DataDir).TrimEnd('\')
  $app = Join-Path $install 'lexair_geo.exe'
  $node = Join-Path $install 'servidor\node\node.exe'
  $postgres = Join-Path $install 'servidor\pg\bin\postgres.exe'
  $pgctl = Join-Path $install 'servidor\pg\bin\pg_ctl.exe'
  $pidFile = Join-Path $data 'postmaster.pid'
  $pidResidual = $false

  # Se cierra primero la interfaz para que no vuelva a arrancar el servidor.
  foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $app })) {
    $proc = Get-Process -Id $p.ProcessId -ErrorAction Stop
    if (-not $proc.CloseMainWindow()) { throw 'No se pudo pedir el cierre de la ventana de VIGÍA.' }
    if (-not $proc.WaitForExit(20000)) { throw 'VIGÍA no se cerró. Guarde su trabajo y cierre la ventana.' }
  }
  # El Node empaquetado es exclusivo de esta instalación; no tocar otros Node.
  foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $node })) {
    Stop-Process -Id $p.ProcessId -ErrorAction Stop
    $proc = Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
    if ($proc -and -not $proc.WaitForExit(15000)) { throw 'El servidor de VIGÍA no se detuvo.' }
  }
  if (Test-Path -LiteralPath $pidFile) {
    $lines = @(Get-Content -LiteralPath $pidFile -TotalCount 2)
    $pgPid = 0
    if ($lines.Count -lt 2 -or -not [int]::TryParse($lines[0].Trim(), [ref]$pgPid) -or $pgPid -le 0) {
      throw 'No se puede verificar el estado de la base. No se han borrado los datos.'
    }
    if ([IO.Path]::GetFullPath($lines[1].Trim()).TrimEnd('\') -ne $data) {
      throw 'El registro de la base apunta a otra carpeta. No se han borrado los datos.'
    }
    $pg = Get-CimInstance Win32_Process -Filter "ProcessId=$pgPid"
    if (-not $pg) {
      # No borrar el PID aquí, tampoco en la opción de conservar. El código 2
      # informa al instalador, que vuelve a verificar antes de borrar nada.
      $pidResidual = $true
    } else {
      # Un PID reutilizado, una instalación distinta o un binario inaccesible
      # no autorizan a detener procesos ni a tratar el registro como residual.
      if ($pg.ExecutablePath -ne $postgres -or -not (Test-Path -LiteralPath $pgctl)) {
        throw 'No se puede verificar que la base activa pertenezca a esta instalación. No se han borrado los datos.'
      }
      & $pgctl -D $data -m fast -w -t 45 stop 2>&1 | Out-Null
      if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $pidFile)) {
        throw 'PostgreSQL no confirmó un cierre seguro. No se han borrado los datos.'
      }
    }
  }
  # Comprobar que la aplicación no se haya vuelto a abrir durante el cierre.
  if (@(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $app -or $_.ExecutablePath -eq $node }).Count -gt 0) {
    throw 'VIGÍA se volvió a abrir durante la instalación.'
  }
  if ($pidResidual) {
    # Conservador: no tratar como residual si hay PostgreSQL, una interfaz de
    # VIGÍA o cualquier Node en ejecución, incluso desde otra carpeta. No se
    # detiene ninguno de ellos. Un fallo al consultar procesos también bloquea.
    $activos = @(Get-CimInstance Win32_Process | Where-Object {
      $_.Name -in @('postgres.exe', 'lexair_geo.exe', 'node.exe')
    })
    if ($activos.Count -gt 0 -or (Get-CimInstance Win32_Process -Filter "ProcessId=$pgPid")) {
      throw 'Hay procesos activos o el PID cambió. No se han borrado los datos.'
    }
    if (-not $StatusFile) { throw 'Falta archivo de estado para comunicar el PID residual.' }
    [IO.File]::WriteAllText($StatusFile, 'PID_RESIDUAL', [Text.Encoding]::ASCII)
    exit 2
  }
  exit 0
} catch {
  Write-Error $_ -ErrorAction Continue
  exit 1
}
