$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Emit([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
try {
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  $ext = [System.WindowsRuntimeSystemExtensions].GetMethods()
  $asTaskOp = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
  $asTaskAct = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1
  function AwaitOp($op, [Type]$type) { $t = $asTaskOp.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; return $t.Result }
  function AwaitAct($op) { $t = $asTaskAct.Invoke($null, @($op)); $t.Wait(-1) | Out-Null }
  $null = [Windows.Media.SpeechRecognition.SpeechRecognizer, Windows.Media.SpeechRecognition, ContentType = WindowsRuntime]
  $rec = New-Object Windows.Media.SpeechRecognition.SpeechRecognizer
  $topic = New-Object Windows.Media.SpeechRecognition.SpeechRecognitionTopicConstraint([Windows.Media.SpeechRecognition.SpeechRecognitionScenario]::Dictation, 'dictation')
  $rec.Constraints.Add($topic)
  $comp = AwaitOp ($rec.CompileConstraintsAsync()) ([Windows.Media.SpeechRecognition.SpeechRecognitionCompilationResult])
  if ([string]$comp.Status -ne 'Success') { Emit ("E`tcompile_" + $comp.Status); exit 3 }
  $session = $rec.ContinuousRecognitionSession
  $session.AutoStopSilenceTimeout = [TimeSpan]::FromHours(12)
  Register-ObjectEvent -InputObject $session -EventName ResultGenerated -SourceIdentifier rec | Out-Null
  Register-ObjectEvent -InputObject $session -EventName Completed -SourceIdentifier done | Out-Null
  Register-ObjectEvent -InputObject $rec -EventName HypothesisGenerated -SourceIdentifier hyp | Out-Null
  AwaitAct ($session.StartAsync())
  Emit ("READY`t" + $rec.CurrentLanguage.LanguageTag + "`tWindows online speech")
  $restarts = 0
  while ($true) {
    $e = Wait-Event -Timeout 30
    if (-not $e) { Emit 'PING'; continue }
    $id = $e.SourceIdentifier
    $args2 = $e.SourceEventArgs
    Remove-Event -EventIdentifier $e.EventIdentifier
    if ($id -eq 'rec' -and $args2) {
      $r = $args2.Result
      $conf = switch ([string]$r.Confidence) { 'High' { 0.9 } 'Medium' { 0.65 } 'Low' { 0.35 } default { 0 } }
      if ($r.Text) { Emit ("R`t" + $r.Text + "`t" + $conf + "`tonline") }
    }
    elseif ($id -eq 'hyp' -and $args2) { Emit ("H`t" + $args2.Hypothesis.Text) }
    elseif ($id -eq 'done') {
      $why = [string]$args2.Status
      if ($why -eq 'Success' -or $why -eq 'TimeoutExceeded' -or $why -eq 'PauseLimitExceeded') { $restarts = 0 } else { $restarts++ }
      if ($restarts -gt 3) { Emit ("E`tsession_" + $why); exit 4 }
      Start-Sleep -Milliseconds 300
      AwaitAct ($session.StartAsync())
    }
  }
} catch { Emit ("E`t" + ($_.Exception.Message -replace "[`r`n`t]", ' ')); exit 1 }
