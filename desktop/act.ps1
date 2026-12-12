$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$a = ConvertFrom-Json '__ARGS__'
function Clean([string]$s) { return ($s -replace '[\*\?\[\]`]', '').Trim() }
function StartMenuLinks() {
  $roots = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs")
  return Get-ChildItem -Path $roots -Recurse -Filter *.lnk -ErrorAction SilentlyContinue
}
function Best($list, [string]$n, [scriptblock]$name) {
  $exact = $list | Where-Object { (& $name $_) -eq $n } | Select-Object -First 1
  if ($exact) { return $exact }
  return $list | Where-Object { (& $name $_) -like "*$n*" } | Sort-Object { (& $name $_).Length } | Select-Object -First 1
}
try {
  switch ($a.op) {
    'media' {
      $sig = '[DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);'
      $k = Add-Type -MemberDefinition $sig -Name JarvisKeys -Namespace JarvisWin -PassThru
      $codes = @{ 'play_pause' = 0xB3; 'next' = 0xB0; 'previous' = 0xB1; 'stop' = 0xB2; 'mute' = 0xAD; 'volume_down' = 0xAE; 'volume_up' = 0xAF }
      $vk = [byte]$codes[[string]$a.key]
      if (-not $vk) { "ERR`tunknown key"; break }
      $times = [math]::Max(1, [math]::Min(25, [int]$a.times))
      for ($i = 0; $i -lt $times; $i++) { $k::keybd_event($vk, 0, 0, [UIntPtr]::Zero); $k::keybd_event($vk, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40 }
      "OK`t" + $a.key
    }
    'open_app' {
      $n = Clean $a.name
      if (-not $n) { "ERR`tno name"; break }
      if ($a.target) { Start-Process ([string]$a.target); "OPENED`t" + $n; break }
      $app = $null
      try { $app = Best @(Get-StartApps) $n { param($x) $x.Name } } catch {}
      if ($app) { Start-Process ('shell:AppsFolder\' + $app.AppID); "OPENED`t" + $app.Name; break }
      $lnk = Best @(StartMenuLinks) $n { param($x) $x.BaseName }
      if ($lnk) { Start-Process $lnk.FullName; "OPENED`t" + $lnk.BaseName; break }
      "NOTFOUND`t" + $n
    }
    'open_url' {
      $u = [string]$a.url
      if ($u -notmatch '^https?://[^\s"]+$') { "ERR`tnot a web address"; break }
      Start-Process $u; "OPENED`t" + $u
    }
    'find_file' {
      $n = Clean $a.words
      $roots = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), (Join-Path $env:USERPROFILE 'Downloads'), (Join-Path $env:USERPROFILE 'Pictures'), (Join-Path $env:USERPROFILE 'Music'), (Join-Path $env:USERPROFILE 'Videos'))
      if ($env:OneDrive) { $roots += $env:OneDrive }
      $roots = $roots | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
      $parts = $n -split '\s+' | Where-Object { $_ }
      $hits = Get-ChildItem -Path $roots -Recurse -Depth 4 -ErrorAction SilentlyContinue | Where-Object { $nm = $_.Name; -not ($parts | Where-Object { $nm -notlike "*$_*" }) } | Sort-Object LastWriteTime -Descending | Select-Object -First 10
      if (-not $hits) { "NOTFOUND`t" + $n; break }
      foreach ($h in $hits) { "FILE`t" + $h.FullName + "`t" + $(if ($h.PSIsContainer) { 'folder' } else { 'file' }) + "`t" + $h.LastWriteTime.ToString('yyyy-MM-dd') }
    }
    'open_path' {
      $p = [string]$a.path
      if (-not (Test-Path -LiteralPath $p)) { "NOTFOUND`t" + $p; break }
      $ext = [IO.Path]::GetExtension($p).ToLower()
      if (@('.exe', '.bat', '.cmd', '.ps1', '.vbs', '.js', '.jse', '.wsf', '.msi', '.com', '.scr', '.reg', '.hta', '.lnk', '.url') -contains $ext) { "ERR`tprograms and scripts are not opened this way"; break }
      Invoke-Item -LiteralPath $p; "OPENED`t" + $p
    }
    'lock' { rundll32.exe user32.dll,LockWorkStation; "OK`tlocked" }
    'startup' {
      $dest = Join-Path ([Environment]::GetFolderPath('Startup')) 'Jarvis.lnk'
      if ($a.on -eq $false) { if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest }; "OK`toff"; break }
      if ($a.on -eq $null) { if (Test-Path -LiteralPath $dest) { "OK`ton" } else { "OK`toff" }; break }
      $lnk = StartMenuLinks | Where-Object { $_.BaseName -like 'Jarvis*' } | Sort-Object { $_.BaseName.Length } | Select-Object -First 1
      if ($lnk) { Copy-Item -LiteralPath $lnk.FullName -Destination $dest -Force; "OK`ton`t" + $lnk.FullName; break }
      $app = $null
      try { $app = @(Get-StartApps) | Where-Object { $_.Name -like 'Jarvis*' } | Sort-Object { $_.Name.Length } | Select-Object -First 1 } catch {}
      if (-not $app) { "NOTFOUND`tJarvis"; break }
      $sh = New-Object -ComObject WScript.Shell
      $s = $sh.CreateShortcut($dest); $s.TargetPath = "$env:WINDIR\explorer.exe"; $s.Arguments = 'shell:AppsFolder\' + $app.AppID; $s.Save()
      "OK`ton`t" + $app.AppID
    }
    default { "ERR`tunknown op" }
  }
} catch { "ERR`t" + ($_.Exception.Message -replace "[`r`n`t]", ' ') }
