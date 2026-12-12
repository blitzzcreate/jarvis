$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Emit([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
$a = ConvertFrom-Json '__ARGS__'
$BIN_URL = 'https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-x64.zip'
$BIN_SHA = 'ECCA07B277D943E9B9F4712856A144B857271A6B333104E511E1988E80DB582B'
$MODELS = @{
  'base.en'  = @{ url = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin'; sha = 'A03779C86DF3323075F5E796CB2CE5029F00EC8869EEE3FDFB897AFE36C6D002' }
  'small.en' = @{ url = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin'; sha = 'C6138D6D58ECC8322097E0F987C32F1BE8BB0A18532A3F88F734D1BBF9C41E5D' }
}
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Add-Type -AssemblyName System.Net.Http
  $root = Join-Path $env:LOCALAPPDATA 'Jarvis\whisper'
  $exe = Join-Path $root 'Release\whisper-stream.exe'
  $name = [string]$a.model
  if (-not $MODELS.ContainsKey($name)) { $name = 'base.en' }
  $m = $MODELS[$name]
  $model = Join-Path $root ('ggml-' + $name + '.bin')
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
    $out = [IO.File]::Create($part)
    $buf = New-Object byte[] 1048576
    $done = 0; $last = -1
    try {
      while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
        $out.Write($buf, 0, $n); $done += $n
        if ($total) { $pct = [int][math]::Floor(100 * $done / $total); if ($pct -ne $last -and $pct % 5 -eq 0) { Emit ("PROG`t" + $label + "`t" + $pct); $last = $pct } }
      }
    } finally { $out.Close(); $in.Close(); $hc.Dispose() }
    if ((Hash $part) -ne $sha) { Remove-Item -LiteralPath $part -Force; throw ("checksum mismatch for " + $label + "; nothing was installed") }
    Move-Item -LiteralPath $part -Destination $dest -Force
  }
  if ($a.op -eq 'status') {
    Emit ("STATUS`t" + [bool](Test-Path -LiteralPath $exe) + "`t" + [bool](Test-Path -LiteralPath $model) + "`t" + $exe + "`t" + $model)
    exit 0
  }
  New-Item -ItemType Directory -Force -Path $root | Out-Null
  $sys = [Environment]::SystemDirectory
  $missing = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'vcomp140.dll') | Where-Object { -not (Test-Path (Join-Path $sys $_)) }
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
    $zip = Join-Path $root 'whisper-bin-x64.zip'
    Fetch $BIN_URL $zip $BIN_SHA 'program'
    Expand-Archive -LiteralPath $zip -DestinationPath $root -Force
    Remove-Item -LiteralPath $zip -Force
  }
  Emit "STEP`tmodel"
  Fetch $m.url $model $m.sha 'model'
  Emit ("DONE`t" + $exe + "`t" + $model)
} catch { Emit ("ERR`t" + ($_.Exception.Message -replace "[`r`n`t]", ' ')) ; exit 1 }
