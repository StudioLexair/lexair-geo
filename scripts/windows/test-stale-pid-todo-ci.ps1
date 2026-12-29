# Integración destructiva EXCLUSIVAMENTE en un runner CI efímero con base ficticia.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP -or -not $env:GITHUB_WORKSPACE) { throw 'Solo ejecutar en runner CI efímero' }
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$installer = Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*TodoEnUno-x64.exe' | Select-Object -First 1
if (-not $installer) { throw 'Falta instalador TodoEnUno candidato' }
$old = Join-Path $env:RUNNER_TEMP 'VigiaAnteriorFicticio'
$new = Join-Path $env:RUNNER_TEMP 'VigiaNuevaFicticia'
$data = Join-Path $env:LOCALAPPDATA 'VIGIA\datos'
$pidFile = Join-Path $data 'postmaster.pid'
$marker = Join-Path $data 'marcador-ficticio.txt'
$log = Join-Path $env:RUNNER_TEMP 'vigia-pg-ficticio.log'
$port = 55432
if (Test-Path -LiteralPath $data) { throw 'El runner no está limpio: abortar sin modificar datos' }
if (@(Get-CimInstance Win32_Process | Where-Object { $_.Name -in @('postgres.exe','lexair_geo.exe','node.exe') }).Count -gt 0) { throw 'El runner no está aislado' }
$tree = [System.Windows.Automation.TreeScope]::Descendants
$any = [System.Windows.Automation.Condition]::TrueCondition
function Click-Button($window, [string]$pattern) {
  foreach ($el in $window.FindAll($tree, $any)) {
    if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and $el.Current.Name -match $pattern -and $el.Current.IsEnabled) {
      $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
      return $true
    }
  }
  return $false
}
function Click-FinishWithoutLaunching($window) {
  $elements = $window.FindAll($tree, $any)
  $finish = $null
  foreach ($el in $elements) {
    if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and $el.Current.Name -match '^Finalizar$' -and $el.Current.IsEnabled) { $finish = $el }
  }
  if (-not $finish) { return $false }
  foreach ($el in $elements) {
    if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::CheckBox -and $el.Current.Name -match 'Abrir VIG') {
      $toggle = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
      if ($toggle.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On) { $toggle.Toggle() }
    }
  }
  $finish.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  return $true
}
function Stop-CiApp([string]$installDir) {
  # Solo se puede cerrar el ejecutable exacto instalado por este ensayo CI.
  $exe = Join-Path $installDir 'lexair_geo.exe'
  foreach ($item in @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq $exe })) {
    $proc = Get-Process -Id $item.ProcessId -ErrorAction Stop
    [void]$proc.CloseMainWindow()
    if (-not $proc.WaitForExit(15000)) {
      Stop-Process -Id $proc.Id -Force -ErrorAction Stop
      if (-not $proc.WaitForExit(15000)) { throw 'No se cerró la app ficticia del runner' }
    }
  }
}
function Run-UI([bool]$keep) {
  $p = Start-Process -FilePath $installer.FullName -ArgumentList @('/NORESTART','/ROLE=local',"/DIR=`"$new`"") -PassThru
  $chosen = $false; $confirmed = $false; $closed = $false
  try {
    $until = (Get-Date).AddMinutes(15)
    while ((Get-Date) -lt $until -and -not $p.HasExited) {
      foreach ($w in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $any)) {
        if ($w.Current.Name -notmatch '^Instalar( - VIGÍA \(Lexair Geo\))?$') { continue }
        $els = $w.FindAll($tree, $any)
        $text = ($els | ForEach-Object { $_.Current.Name }) -join ' '
        if ($text -match 'Desea CONSERVAR la base de datos') {
          if ($chosen) { throw 'Pregunta de conservación repetida' }
          $chosen = $true
          if ($keep) { [void](Click-Button $w '^S[ií]$') } else { [void](Click-Button $w '^No$') }
        } elseif ($text -match 'Eliminar PERMANENTEMENTE la base') {
          if ($keep) { throw 'Se pidió borrar al conservar' }
          $confirmed = $true; [void](Click-Button $w '^S[ií]$')
        } elseif ($text -match 'Para continuar se cerrar') {
          $closed = $true; [void](Click-Button $w '^S[ií]$')
        } elseif ($text -match 'No se pudo cerrar o verificar|No se pudo borrar|No se puede comprobar|La carpeta de datos es un enlace') {
          throw "El instalador bloqueó el ensayo: $text"
        } elseif (Click-FinishWithoutLaunching $w) {
        } elseif (Click-Button $w '^Instalar$') {
        } else {
          foreach ($el in $els) {
            if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::RadioButton -and $el.Current.Name -match '^Acepto') {
              $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
            }
          }
          [void](Click-Button $w '^Siguiente')
        }
      }
      Start-Sleep -Milliseconds 500
      $p.Refresh()
    }
    if (-not $p.HasExited) { throw 'Tiempo agotado en instalador TodoEnUno' }
    if ($p.ExitCode -ne 0 -or -not $chosen -or -not $closed -or (-not $keep -and -not $confirmed)) { throw "Instalación incompleta: exit=$($p.ExitCode) conservar=$keep" }
  } finally {
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  }
}
function Start-TestPg([string]$ctl) {
  # No canalizar pg_ctl: el servidor puede heredar la tubería y mantenerla
  # abierta. Esperar únicamente al proceso pg_ctl, nunca al árbol de procesos.
  $p = Start-Process -FilePath $ctl -ArgumentList @('-D',"`"$data`"",'-o',"`"-p $port`"",'-l',"`"$log`"",'-w','-t','60','start') -PassThru -NoNewWindow
  if (-not $p.WaitForExit(90000)) { throw 'Tiempo agotado al arrancar PostgreSQL ficticio' }
  if ($p.ExitCode -ne 0) { throw 'No arrancó el PostgreSQL ficticio' }
}
function Stop-TestPg([string]$ctl) {
  $p = Start-Process -FilePath $ctl -ArgumentList @('-D',"`"$data`"",'-m','fast','-w','-t','60','stop') -PassThru -NoNewWindow
  if (-not $p.WaitForExit(90000)) { throw 'Tiempo agotado al detener PostgreSQL ficticio' }
  if ($p.ExitCode -ne 0) { throw 'No se detuvo el PostgreSQL ficticio' }
}
# Instala binarios anteriores en el runner, crea un clúster y una fila ficticia.
Write-Host 'Instalando paquete inicial ficticio.'
$setup = Start-Process -FilePath $installer.FullName -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/ROLE=local',"/DIR=`"$old`"") -PassThru
if (-not $setup.WaitForExit(600000)) { Stop-Process -Id $setup.Id -Force -ErrorAction SilentlyContinue; throw 'Tiempo agotado en instalación inicial' }
if ($setup.ExitCode -ne 0) { throw 'No instaló el paquete inicial' }
$bin = Join-Path $old 'servidor\pg\bin'
$ctl = Join-Path $bin 'pg_ctl.exe'
$psql = Join-Path $bin 'psql.exe'
& (Join-Path $bin 'initdb.exe') -D $data -U ci_ficticio -A trust -E UTF8 --locale=C | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'initdb ficticio falló' }
try {
  Write-Host 'Inicializando clúster y creando fila ficticia.'
  Start-TestPg $ctl
  & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p $port -U ci_ficticio -d postgres -c "CREATE TABLE test_ficticio (valor text); INSERT INTO test_ficticio VALUES ('solo prueba');" | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'No se creó la fila ficticia' }
  $pidLines = @(Get-Content -LiteralPath $pidFile)
  Stop-TestPg $ctl
  if ($pidLines.Count -lt 2) { throw 'Faltan líneas del PID de prueba' }
  $pidLines[0] = '2147483647'
  if (Get-CimInstance Win32_Process -Filter 'ProcessId=2147483647') { throw 'PID de prueba ocupado' }
  [IO.File]::WriteAllLines($pidFile, [string[]]$pidLines, [Text.Encoding]::ASCII)
  'solo ficticio' | Set-Content -LiteralPath $marker -Encoding ascii
  # Igual que el escenario reportado: faltan los binarios previos.
  Remove-Item -LiteralPath $old -Recurse -Force
  Write-Host 'Ensayando conservar con PID residual.'
  Run-UI $true
  Stop-CiApp $new
  if (-not (Test-Path -LiteralPath $pidFile) -or -not (Test-Path -LiteralPath $marker)) { throw 'Conservar modificó datos ficticios' }
  $bin = Join-Path $new 'servidor\pg\bin'
  $ctl = Join-Path $bin 'pg_ctl.exe'; $psql = Join-Path $bin 'psql.exe'
  Start-TestPg $ctl
  $value = (& $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p $port -U ci_ficticio -d postgres -tAc 'SELECT valor FROM test_ficticio').Trim()
  if ($LASTEXITCODE -ne 0 -or $value -ne 'solo prueba') { throw 'La fila ficticia no se conservó' }
  Stop-TestPg $ctl
  [IO.File]::WriteAllLines($pidFile, [string[]]$pidLines, [Text.Encoding]::ASCII)
  # Eliminar también estos binarios antes de ensayar la opción de borrar.
  Remove-Item -LiteralPath $new -Recurse -Force
  Write-Host 'Ensayando borrar con PID residual.'
  Run-UI $false
  Stop-CiApp $new
  if (Test-Path -LiteralPath $data) { throw 'La base ficticia no se borró tras confirmar' }
  Write-Host 'PID residual: conservar y borrar verificados con PostgreSQL ficticio.'
  # Nuevo clúster ficticio: comprobar que borrar también detiene una base
  # realmente activa, usando el ejecutable de la instalación seleccionada.
  & (Join-Path $bin 'initdb.exe') -D $data -U ci_ficticio -A trust -E UTF8 --locale=C | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'Segundo initdb ficticio falló' }
  Start-TestPg $ctl
  $activeId = [int](@(Get-Content -LiteralPath $pidFile -TotalCount 1)[0])
  if (-not (Get-CimInstance Win32_Process -Filter "ProcessId=$activeId")) { throw 'PostgreSQL ficticio no está activo' }
  Write-Host 'Ensayando borrar con PostgreSQL realmente activo.'
  Run-UI $false
  Stop-CiApp $new
  if (Test-Path -LiteralPath $data) { throw 'La base activa ficticia no se borró' }
  if (Get-CimInstance Win32_Process -Filter "ProcessId=$activeId") { throw 'El proceso de PostgreSQL ficticio no terminó' }
  Write-Host 'TodoEnUno: PID residual y PostgreSQL activo verificados con datos ficticios.'
} finally {
  if ((Test-Path -LiteralPath $ctl) -and (Test-Path -LiteralPath $pidFile)) {
    & $ctl -D $data -m fast -w -t 30 stop 2>&1 | Out-Host
  }
}
