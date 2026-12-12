$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Emit([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
$a = ConvertFrom-Json '__ARGS__'
# Piper, a speech voice that runs on this PC. Pinned release and voices, each checked against its SHA-256 before use.
$BIN_URL = 'https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_windows_amd64.zip'
$BIN_SHA = 'F3C58906402B24F3A96D92145F58ACBA6D86C9B5DB896D207F78DC80811EFCEA'
$HF = 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/'
$VOICES = @{
  'alan'     = @{ file = 'en_GB-alan-medium'; path = 'alan/medium/'; dataset = 'alan'; sha = '149984FF0AEDB53D9D5A0051F5CE5D0532BCA5237D7A8F16EC624D4D98904DD1' }
  'northern' = @{ file = 'en_GB-northern_english_male-medium'; path = 'northern_english_male/medium/'; dataset = 'northern_english_male'; sha = '41199D55776C142C151E018CF77BEA80CA5F01B7B834F81CD781DF5B751BF2FB' }
}
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Add-Type -AssemblyName System.Net.Http
  $root = Join-Path $env:LOCALAPPDATA 'Jarvis\piper'
  $exe = Join-Path $root 'piper\piper.exe'
  $out = Join-Path $root 'out'
  $name = [string]$a.voice
  if (-not $VOICES.ContainsKey($name)) { $name = 'alan' }
  $v = $VOICES[$name]
  $model = Join-Path $root ('voices\' + $v.file + '.onnx')
  $config = $model + '.json'
  function Hash([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToUpper() }
  function Fetch([string]$url, [string]$dest, [string]$sha, [string]$label) {
    if ((Test-Path -LiteralPath $dest) -and ((Hash $dest) -eq $sha)) { Emit ("HAVE`t" + $label); return }
    $part = $dest + '.part'
    $hc = New-Object System.Net.Http.HttpClient
    $hc.Timeout = [TimeSpan]::FromMinutes(60)
    $resp = $hc.GetAsync($url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result
    if (-not $resp.IsSuccessStatusCode) { throw ("download of " + $label + " failed (" + [int]$resp.StatusCode + ")") }
    $total = $resp.Content.Headers.ContentLength
    $in = $resp.Content.ReadAsStreamAsync().Result
    $o = [IO.File]::Create($part)
    $buf = New-Object byte[] 1048576
    $done = 0; $last = -1
    try {
      while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
        $o.Write($buf, 0, $n); $done += $n
        if ($total) { $pct = [int][math]::Floor(100 * $done / $total); if ($pct -ne $last -and $pct % 5 -eq 0) { Emit ("PROG`t" + $label + "`t" + $pct); $last = $pct } }
      }
    } finally { $o.Close(); $in.Close(); $hc.Dispose() }
    if ((Hash $part) -ne $sha) { $got = (Get-Item -LiteralPath $part).Length; Remove-Item -LiteralPath $part -Force; throw ("checksum mismatch for " + $label + " (" + $got + " bytes" + $(if ($total) { " of " + $total } else { "" }) + "); nothing was installed") }
    Move-Item -LiteralPath $part -Destination $dest -Force
  }
  if ($a.op -eq 'status') {
    Emit ("STATUS`t" + [bool](Test-Path -LiteralPath $exe) + "`t" + [bool](Test-Path -LiteralPath $model) + "`t" + $exe + "`t" + $model)
    exit 0
  }
  New-Item -ItemType Directory -Force -Path $root, (Join-Path $root 'voices'), $out | Out-Null
  $sys = [Environment]::SystemDirectory
  $missing = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') | Where-Object { -not (Test-Path (Join-Path $sys $_)) }
  if ($missing) {
    Emit "STEP`truntime"
    $vc = Join-Path $root 'vc_redist.x64.exe'
    $hc = New-Object System.Net.Http.HttpClient
    $bytes = $hc.GetByteArrayAsync('https://aka.ms/vs/17/release/vc_redist.x64.exe').Result
    [IO.File]::WriteAllBytes($vc, $bytes); $hc.Dispose()
    $sig = Get-AuthenticodeSignature -LiteralPath $vc
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { Remove-Item -LiteralPath $vc -Force; throw 'the Visual C++ runtime download was not signed by Microsoft' }
    $p = Start-Process -FilePath $vc -ArgumentList '/install', '/quiet', '/norestart' -Verb RunAs -Wait -PassThru
    Remove-Item -LiteralPath $vc -Force -ErrorAction SilentlyContinue
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010 -and $p.ExitCode -ne 1638) { throw ("the Visual C++ runtime did not install (code " + $p.ExitCode + ")") }
  }
  if (-not (Test-Path -LiteralPath $exe)) {
    Emit "STEP`tprogram"
    $zip = Join-Path $root 'piper_windows_amd64.zip'
    Fetch $BIN_URL $zip $BIN_SHA 'program'
    Expand-Archive -LiteralPath $zip -DestinationPath $root -Force
    Remove-Item -LiteralPath $zip -Force
  }
  Emit "STEP`tvoice"
  Fetch ($HF + $v.path + $v.file + '.onnx') $model $v.sha 'voice'
  # The voice's small settings file has no published SHA-256: accept it only if it reads as the matching Piper voice config.
  # (Checked as text: Windows PowerShell's ConvertFrom-Json refuses it, because its phoneme table has keys "x" and "X".)
  $hc = New-Object System.Net.Http.HttpClient
  $bytes = $hc.GetByteArrayAsync($HF + $v.path + $v.file + '.onnx.json').Result; $hc.Dispose()
  if ($bytes.Length -gt 65536 -or $bytes.Length -lt 500) { throw 'the voice settings file was not what I expected' }
  $txt = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes)
  if ($txt -notmatch ('"dataset"\s*:\s*"' + [regex]::Escape($v.dataset) + '"') -or $txt -notmatch '"sample_rate"\s*:\s*\d+' -or $txt -notmatch '"phoneme_id_map"\s*:\s*\{' -or $txt.TrimStart()[0] -ne '{') { throw 'the voice settings file was not what I expected' }
  [IO.File]::WriteAllBytes($config, $bytes)
  Get-ChildItem -LiteralPath $out -Filter '*.wav' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Emit ("DONE`t" + $exe + "`t" + $model + "`t" + $out + "`t" + $name)
} catch { Emit ("ERR`t" + ($_.Exception.Message -replace "[`r`n`t]", ' ')) ; exit 1 }
