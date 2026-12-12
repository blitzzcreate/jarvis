$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Emit([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
try {
  Add-Type -AssemblyName System.Speech
  $all = @([System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers())
  if ($all.Count -eq 0) { Emit "E`tno_recognizer"; exit 2 }
  $info = $all | Where-Object { $_.Culture.Name -eq 'en-US' } | Select-Object -First 1
  if (-not $info) { $info = $all | Where-Object { $_.Culture.TwoLetterISOLanguageName -eq 'en' } | Select-Object -First 1 }
  if (-not $info) { $info = $all[0] }
  $r = New-Object System.Speech.Recognition.SpeechRecognitionEngine($info)
  $wake = New-Object System.Speech.Recognition.Choices
  $wake.Add([string[]]@('Jarvis', 'Hey Jarvis', 'OK Jarvis', 'Okay Jarvis'))
  $gb = New-Object System.Speech.Recognition.GrammarBuilder
  $gb.Culture = $info.Culture
  $gb.Append($wake)
  $gb.AppendDictation()
  $g1 = New-Object System.Speech.Recognition.Grammar($gb)
  $g1.Name = 'wake'
  $g1.Priority = 2
  $short = New-Object System.Speech.Recognition.Choices
  $short.Add([string[]]@('Jarvis', 'Hey Jarvis', 'Good morning Jarvis', 'Good night Jarvis', 'Thank you Jarvis', 'Thanks Jarvis', 'Jarvis stop', 'Stop', 'Stop talking', 'Never mind', 'Cancel'))
  $gb2 = New-Object System.Speech.Recognition.GrammarBuilder
  $gb2.Culture = $info.Culture
  $gb2.Append($short)
  $g2 = New-Object System.Speech.Recognition.Grammar($gb2)
  $g2.Name = 'short'
  $g2.Priority = 3
  $g3 = New-Object System.Speech.Recognition.DictationGrammar
  $g3.Name = 'free'
  $r.LoadGrammar($g1)
  $r.LoadGrammar($g2)
  $r.LoadGrammar($g3)
  $r.SetInputToDefaultAudioDevice()
  Register-ObjectEvent -InputObject $r -EventName SpeechRecognized -SourceIdentifier rec | Out-Null
  Register-ObjectEvent -InputObject $r -EventName SpeechHypothesized -SourceIdentifier hyp | Out-Null
  Register-ObjectEvent -InputObject $r -EventName RecognizeCompleted -SourceIdentifier done | Out-Null
  $r.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
  Emit ("READY`t" + $info.Culture.Name + "`t" + $info.Name)
  while ($true) {
    $e = Wait-Event -Timeout 30
    if (-not $e) { Emit 'PING'; continue }
    $id = $e.SourceIdentifier
    $res = $null
    if ($e.SourceEventArgs) { $res = $e.SourceEventArgs.Result }
    Remove-Event -EventIdentifier $e.EventIdentifier
    if ($id -eq 'rec' -and $res) { Emit ("R`t" + $res.Text + "`t" + [math]::Round($res.Confidence, 2) + "`t" + $res.Grammar.Name) }
    elseif ($id -eq 'hyp' -and $res) { Emit ("H`t" + $res.Text) }
    elseif ($id -eq 'done') { Emit "E`tstopped"; break }
  }
} catch { Emit ("E`t" + ($_.Exception.Message -replace "[`r`n`t]", ' ')); exit 1 }
