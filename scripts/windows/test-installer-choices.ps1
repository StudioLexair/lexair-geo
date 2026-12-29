# Solo en runner CI desechable. Comprueba las dos opciones con datos ficticios.
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -or -not $env:RUNNER_TEMP) { throw 'Solo debe ejecutarse en un runner CI efímero' }
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$exe = (Get-ChildItem (Join-Path $env:GITHUB_WORKSPACE 'out') -Filter '*Cliente-x64.exe' | Select-Object -First 1).FullName
if (-not $exe) { throw 'Falta el instalador de cliente' }
$root = Join-Path $env:RUNNER_TEMP 'VigiaChoices'
$data = Join-Path $env:LOCALAPPDATA 'VIGIA\datos'
$marker = Join-Path $data 'solo-datos-ficticios.txt'
$trueCondition = [System.Windows.Automation.Condition]::TrueCondition
$tree = [System.Windows.Automation.TreeScope]::Descendants
$buttonType = [System.Windows.Automation.ControlType]::Button

function Click-Button($window, [string]$pattern) {
  foreach ($el in $window.FindAll($tree, $trueCondition)) {
    if ($el.Current.ControlType -eq $buttonType -and $el.Current.Name -match $pattern -and $el.Current.IsEnabled) {
      $invoke = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
      $invoke.Invoke()
      return $true
    }
  }
  return $false
}
function Run-Choice([bool]$keep, [bool]$testRetry = $false, [bool]$stalePid = $false) {
  New-Item -ItemType Directory -Force $data | Out-Null
  'ficticio' | Set-Content -LiteralPath $marker
  $fakePid = Join-Path $data 'postmaster.pid'
  if ($testRetry) { @([string]$PID, $data) | Set-Content -LiteralPath $fakePid }
  if ($stalePid) {
    if (Get-CimInstance Win32_Process -Filter 'ProcessId=2147483647') { throw 'PID de prueba ocupado' }
    if (@(Get-CimInstance Win32_Process | Where-Object { $_.Name -in @('postgres.exe','lexair_geo.exe','node.exe') }).Count -gt 0) { throw 'El runner no está aislado' }
    @('2147483647', $data) | Set-Content -LiteralPath $fakePid
  }
  $p = Start-Process -FilePath $exe -ArgumentList @('/NORESTART','/ROLE=cliente',"/DIR=$root") -PassThru
  $chosen = $false; $confirmed = $false; $closed = $false; $blocked = $false
  try {
    $until = (Get-Date).AddMinutes(5)
    while ((Get-Date) -lt $until -and -not $p.HasExited) {
      $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $trueCondition)
      foreach ($w in $windows) {
        if ($w.Current.Name -notmatch '^Instalar( - VIGÍA \(Lexair Geo\))?$') { continue }
        $els = $w.FindAll($tree, $trueCondition)
        $text = ($els | ForEach-Object { $_.Current.Name }) -join ' '
        if ($text -match 'Desea CONSERVAR la base de datos') {
          if ($chosen) { throw 'La pregunta de conservación apareció más de una vez' }
          $chosen = $true
          if ($keep) { [void](Click-Button $w '^S[ií]$') } else { [void](Click-Button $w '^No$') }
        } elseif ($text -match 'Eliminar PERMANENTEMENTE la base') {
          if ($keep) { throw 'Se pidió borrar durante la prueba de conservación' }
          $confirmed = $true
          [void](Click-Button $w '^S[ií]$')
        } elseif ($text -match 'Para continuar se cerrar') {
          $closed = $true
          [void](Click-Button $w '^S[ií]$')
        } elseif ($text -match 'No se pudo cerrar o verificar|No se pudo borrar|No se puede comprobar') {
          if (-not $testRetry -or $blocked -or -not (Test-Path -LiteralPath $marker)) { throw "Error inesperado o datos perdidos: $text" }
          # El PID es falso y solo existe en este runner: simular corrección para reintentar.
          $blocked = $true; $chosen = $false; $confirmed = $false; $closed = $false
          Remove-Item -LiteralPath $fakePid
          [void](Click-Button $w '^Aceptar$')
        } elseif ($text -match 'Resumen de la instalaci') {
          foreach ($el in $els) {
            if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::CheckBox -and $el.Current.Name -match 'Abrir VIG') {
              $toggle = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
              if ($toggle.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On) { $toggle.Toggle() }
            }
          }
          [void](Click-Button $w '^Finalizar$')
        } elseif (Click-Button $w '^Finalizar$') {
          # El proceso puede tardar unos segundos en salir.
        } elseif (Click-Button $w '^Instalar$') {
        } else {
          # La página de licencia requiere marcar «Acepto» antes de Siguiente.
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
    if (-not $p.HasExited) { throw 'El asistente interactivo no terminó' }
    if ($p.ExitCode -ne 0 -or -not $chosen -or -not $closed -or (-not $keep -and -not $confirmed) -or ($testRetry -and -not $blocked)) { throw "No se completó la ruta interactiva: exit=$($p.ExitCode), elección=$chosen, confirmación=$confirmed, cierre=$closed" }
    if ((Test-Path -LiteralPath $marker) -ne $keep) { throw 'El resultado de conservación/borrado no coincide con la elección' }
    if ($stalePid -and ((Test-Path -LiteralPath $fakePid) -ne $keep)) { throw 'El PID ficticio no coincide con la opción elegida' }
    Write-Host "Opción interactiva verificada: conservar=$keep, PID residual=$stalePid"
    # Limpieza solo en el runner CI; se verificó antes que conservar no lo toca.
    if ($stalePid -and $keep) { Remove-Item -LiteralPath $fakePid }
  } finally {
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  }
}
Run-Choice $true
Run-Choice $false
Run-Choice $false $true
Run-Choice $true $false $true
Run-Choice $false $false $true
