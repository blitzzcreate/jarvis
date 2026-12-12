param([string]$ArgB64 = '')
# Jarvis's hands on Windows: browser tabs, keys, typing, clicks and a look at the screen.
# Run per command by the Jarvis desktop app: powershell -File hands.ps1 <base64 JSON>. Prints one line: RES<tab><JSON>.
# Keep this file plain ASCII (Windows PowerShell reads a file without a BOM as ANSI).
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Done($r) { [Console]::Out.WriteLine("RES`t" + (ConvertTo-Json -InputObject $r -Compress -Depth 6)); [Console]::Out.Flush() }

$cs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class JarvisHands
{
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public InputUnion u; }
    public delegate bool EnumProc(IntPtr h, IntPtr l);

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] i, int size);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);

    public class Win { public long Handle; public string Title; public string Cls; public uint Pid; public int X, Y, W, H; }

    // Visible top-level windows, topmost first.
    public static List<Win> Windows()
    {
        List<Win> list = new List<Win>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (!IsWindowVisible(h) || IsIconic(h)) return true;
            if ((GetWindowLong(h, -20) & 0x80) != 0) return true;          // tool windows
            int cloaked = 0;
            try { DwmGetWindowAttribute(h, 14, out cloaked, 4); } catch { }
            if (cloaked != 0) return true;
            StringBuilder t = new StringBuilder(512); GetWindowText(h, t, 512);
            if (t.Length == 0) return true;
            StringBuilder c = new StringBuilder(256); GetClassName(h, c, 256);
            RECT r; GetWindowRect(h, out r);
            if (r.Right - r.Left < 80 || r.Bottom - r.Top < 60) return true;
            uint pid; GetWindowThreadProcessId(h, out pid);
            Win w = new Win(); w.Handle = h.ToInt64(); w.Title = t.ToString(); w.Cls = c.ToString(); w.Pid = pid;
            w.X = r.Left; w.Y = r.Top; w.W = r.Right - r.Left; w.H = r.Bottom - r.Top;
            list.Add(w);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static void Focus(long handle)
    {
        IntPtr h = new IntPtr(handle);
        if (IsIconic(h)) ShowWindow(h, 9);
        if (GetForegroundWindow() == h) return;
        Key(0x12, true); Key(0x12, false);                                 // a tap of Alt lets this process change the foreground window
        SetForegroundWindow(h);
        Thread.Sleep(250);
    }

    static void Send(INPUT i) { SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT))); }
    public static void Key(ushort vk, bool down)
    {
        INPUT i = new INPUT(); i.type = 1; i.u.ki.wVk = vk;
        uint f = down ? 0u : 2u;
        if ((vk >= 0x21 && vk <= 0x2E) || vk == 0x5B || vk == 0x5C || vk == 0x6F || vk == 0x90) f |= 1u;   // extended keys
        i.u.ki.dwFlags = f; Send(i);
    }
    public static void Combo(ushort[] mods, ushort key)
    {
        foreach (ushort m in mods) Key(m, true);
        Key(key, true); Key(key, false);
        for (int n = mods.Length - 1; n >= 0; n--) Key(mods[n], false);
        Thread.Sleep(60);
    }
    public static void TypeText(string text)
    {
        foreach (char ch in text)
        {
            if (ch == '\r') continue;
            if (ch == '\n') { Key(0x0D, true); Key(0x0D, false); continue; }
            if (ch == '\t') { Key(0x09, true); Key(0x09, false); continue; }
            INPUT d = new INPUT(); d.type = 1; d.u.ki.wScan = ch; d.u.ki.dwFlags = 4;        // KEYEVENTF_UNICODE
            INPUT u = new INPUT(); u.type = 1; u.u.ki.wScan = ch; u.u.ki.dwFlags = 4 | 2;
            Send(d); Send(u);
            Thread.Sleep(4);
        }
    }
    public static void Click(int x, int y, string button, int count)
    {
        SetCursorPos(x, y); Thread.Sleep(40);
        uint down = button == "right" ? 0x8u : 0x2u, up = button == "right" ? 0x10u : 0x4u;
        for (int n = 0; n < count; n++)
        {
            INPUT d = new INPUT(); d.type = 0; d.u.mi.dwFlags = down; Send(d);
            INPUT u = new INPUT(); u.type = 0; u.u.mi.dwFlags = up; Send(u);
            Thread.Sleep(70);
        }
    }
    public static void Scroll(int x, int y, int notches)
    {
        SetCursorPos(x, y); Thread.Sleep(40);
        INPUT i = new INPUT(); i.type = 0; i.u.mi.dwFlags = 0x800; i.u.mi.mouseData = unchecked((uint)(notches * 120)); Send(i);
    }
}
'@

try {
  if ($ArgB64) { $req = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($ArgB64))) } else { $req = ConvertFrom-Json '{"op":"windows"}' }
  $dir = Join-Path $env:LOCALAPPDATA 'Jarvis'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $sha = [Security.Cryptography.SHA256]::Create()
  $tag = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($cs))) -replace '-', '').Substring(0, 12)
  $dll = Join-Path $dir ('hands_' + $tag + '.dll')
  if (-not (Test-Path -LiteralPath $dll)) {
    try { Add-Type -TypeDefinition $cs -OutputAssembly $dll -OutputType Library } catch { }
  }
  if (Test-Path -LiteralPath $dll) { Add-Type -Path $dll } else { Add-Type -TypeDefinition $cs }
  [void][JarvisHands]::SetProcessDPIAware()

  $isJarvis = { param($t) $t -match '^Jarvis( - |$)' }
  function Proc([uint32]$p) { try { return (Get-Process -Id $p -ErrorAction Stop).ProcessName } catch { return '' } }
  function UIA { Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes }

  $VK = @{ ctrl = 0x11; control = 0x11; shift = 0x10; alt = 0x12; win = 0x5B; windows = 0x5B; enter = 0x0D; return = 0x0D; tab = 0x09; esc = 0x1B; escape = 0x1B;
    backspace = 0x08; delete = 0x2E; del = 0x2E; space = 0x20; up = 0x26; down = 0x28; left = 0x25; right = 0x27; home = 0x24; end = 0x23;
    pageup = 0x21; pagedown = 0x22; insert = 0x2D; printscreen = 0x2C; minus = 0xBD; plus = 0xBB; equals = 0xBB; comma = 0xBC; period = 0xBE; slash = 0xBF }
  function KeyCode([string]$k) {
    $k = $k.Trim().ToLower()
    if ($VK.ContainsKey($k)) { return [uint16]$VK[$k] }
    if ($k -match '^f([1-9]|1[0-2])$') { return [uint16](0x6F + [int]$Matches[1]) }
    if ($k -match '^[a-z0-9]$') { return [uint16][int][char]$k.ToUpper() }
    throw ('unknown key: ' + $k)
  }
  function Combo([string]$combo) {
    $parts = @($combo -split '\+' | Where-Object { $_ -ne '' })
    if (-not $parts.Count) { throw 'no keys given' }
    $codes = @($parts | ForEach-Object { KeyCode $_ })
    $mods = [uint16[]]@(); if ($codes.Count -gt 1) { $mods = [uint16[]]$codes[0..($codes.Count - 2)] }
    [JarvisHands]::Combo($mods, [uint16]$codes[-1])
  }

  # Browser tabs (Chrome, Edge, Brave), read through UI Automation. Only tabs in the tab strip at the top of each window.
  function Tabs {
    UIA
    $AE = [System.Windows.Automation.AutomationElement]
    $cond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::TabItem)
    $out = @(); $wi = 0
    foreach ($w in [JarvisHands]::Windows()) {
      if ($w.Cls -ne 'Chrome_WidgetWin_1' -or (& $isJarvis $w.Title)) { continue }
      $pn = Proc $w.Pid
      if ($pn -notmatch '^(chrome|msedge|brave)$') { continue }
      $wi++
      $root = $AE::FromHandle([IntPtr]$w.Handle)
      foreach ($t in $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)) {
        $r = $t.Current.BoundingRectangle
        if ($r.IsEmpty -or $r.Top -gt ($w.Y + 160)) { continue }
        $sel = $false
        try { $sel = $t.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected } catch { }
        $out += [pscustomobject]@{ el = $t; win = $w; title = [string]$t.Current.Name; browser = $pn; window = $wi; selected = [bool]$sel }
      }
    }
    return $out
  }
  function TabList($tabs) { $n = 0; return @(@($tabs) | ForEach-Object { $n++; [ordered]@{ n = $n; title = $_.title; browser = $_.browser; window = $_.window; selected = $_.selected } }) }
  function PickTabs($tabs) {
    if ($req.n) { $i = [int]$req.n - 1; if ($i -ge 0 -and $i -lt $tabs.Count -and (-not $req.title -or $tabs[$i].title -eq $req.title)) { return @($tabs[$i]) } }
    $words = @(([string]$req.words).ToLower() -split '\s+' | Where-Object { $_.Length -gt 1 })
    if (-not $words.Count) { return @() }
    return @($tabs | Where-Object { $tl = $_.title.ToLower(); -not ($words | Where-Object { -not $tl.Contains($_) }) })
  }
  function SelectTab($t) {
    [JarvisHands]::Focus($t.win.Handle)
    try { $t.el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select() }
    catch { $r = $t.el.Current.BoundingRectangle; [JarvisHands]::Click([int]($r.Left + [Math]::Min(40, $r.Width / 2)), [int]($r.Top + $r.Height / 2), 'left', 1) }
    Start-Sleep -Milliseconds 150
  }
  function CloseTab($t) {
    $btn = $null
    try {
      $bc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)
      $btn = $t.el.FindFirst([System.Windows.Automation.TreeScope]::Children, $bc)
    } catch { }
    if ($btn) { try { $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 200; return } catch { } }
    SelectTab $t; Combo 'ctrl+w'; Start-Sleep -Milliseconds 200
  }

  # A look at the screen for the screen agent: the topmost window that is not Jarvis is brought forward; then a scaled
  # screenshot of the primary screen with that window's clickable parts numbered on it.
  function Look {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    UIA
    $target = @([JarvisHands]::Windows()) | Where-Object { -not (& $isJarvis $_.Title) -and $_.Cls -ne 'Progman' -and $_.Cls -ne 'WorkerW' -and $_.Cls -ne 'Shell_TrayWnd' } | Select-Object -First 1
    if ($target -and $req.focus) { [JarvisHands]::Focus($target.Handle); Start-Sleep -Milliseconds 350 }
    $sb = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $full = New-Object System.Drawing.Bitmap($sb.Width, $sb.Height)
    $g = [System.Drawing.Graphics]::FromImage($full); $g.CopyFromScreen($sb.Left, $sb.Top, 0, 0, $full.Size); $g.Dispose()
    $scale = [Math]::Min(1.0, 1280.0 / $sb.Width)
    $iw = [int]($sb.Width * $scale); $ih = [int]($sb.Height * $scale)
    $img = New-Object System.Drawing.Bitmap($iw, $ih)
    $g = [System.Drawing.Graphics]::FromImage($img)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
    $g.DrawImage($full, 0, 0, $iw, $ih); $full.Dispose()
    $els = @()
    if ($target) {
      $AE = [System.Windows.Automation.AutomationElement]; $CT = [System.Windows.Automation.ControlType]
      $types = @($CT::Button, $CT::Hyperlink, $CT::Edit, $CT::ComboBox, $CT::CheckBox, $CT::RadioButton, $CT::MenuItem, $CT::TabItem, $CT::ListItem, $CT::TreeItem, $CT::SplitButton, $CT::Document)
      $conds = [System.Windows.Automation.Condition[]]@($types | ForEach-Object { New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $_) })
      $cond = New-Object System.Windows.Automation.AndCondition((New-Object System.Windows.Automation.OrCondition -ArgumentList (,$conds)), (New-Object System.Windows.Automation.PropertyCondition($AE::IsOffscreenProperty, $false)))
      $found = $null
      try { $found = $AE::FromHandle([IntPtr]$target.Handle).FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond) } catch { }
      $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(230, 255, 40, 120), 2)
      $font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
      $bg = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(235, 255, 40, 120))
      $n = 0
      if ($found) {
        foreach ($e in $found) {
          if ($n -ge 120) { break }
          $r = $e.Current.BoundingRectangle
          if ($r.IsEmpty -or $r.Width -lt 4 -or $r.Height -lt 4) { continue }
          $cx = $r.Left + $r.Width / 2; $cy = $r.Top + $r.Height / 2
          if ($cx -lt $sb.Left -or $cy -lt $sb.Top -or $cx -ge $sb.Right -or $cy -ge $sb.Bottom) { continue }
          $type = $e.Current.ControlType.ProgrammaticName -replace '^ControlType\.', ''
          $name = ([string]$e.Current.Name).Trim()
          if ($type -eq 'Document' -and $r.Width -gt 400) { continue }
          if (-not $name -and $type -ne 'Edit' -and $type -ne 'ComboBox') { continue }
          $n++
          $x = [int](($r.Left - $sb.Left) * $scale); $y = [int](($r.Top - $sb.Top) * $scale); $w = [Math]::Max(4, [int]($r.Width * $scale)); $h = [Math]::Max(4, [int]($r.Height * $scale))
          $g.DrawRectangle($pen, $x, $y, $w, $h)
          $lbl = [string]$n; $sz = $g.MeasureString($lbl, $font)
          $g.FillRectangle($bg, $x, [Math]::Max(0, $y - $sz.Height + 2), $sz.Width, $sz.Height - 2)
          $g.DrawString($lbl, $font, [System.Drawing.Brushes]::White, $x, [Math]::Max(0, $y - $sz.Height + 2))
          if ($name.Length -gt 60) { $name = $name.Substring(0, 60) }
          $els += [ordered]@{ n = $n; type = $type; name = $name; x = $x; y = $y; w = $w; h = $h; cx = [int]$cx; cy = [int]$cy }
        }
      }
    }
    $g.Dispose()
    $enc = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]72)
    $ms = New-Object System.IO.MemoryStream; $img.Save($ms, $enc, $ep); $img.Dispose()
    $title = ''; if ($target) { $title = $target.Title }
    return [ordered]@{ img = [Convert]::ToBase64String($ms.ToArray()); iw = $iw; ih = $ih; sx = $sb.Left; sy = $sb.Top; scale = $scale; title = $title; app = $(if ($target) { Proc $target.Pid } else { '' }); els = $els }
  }

  switch ([string]$req.op) {
    'windows' { Done @{ windows = @([JarvisHands]::Windows() | Where-Object { -not (& $isJarvis $_.Title) } | Select-Object -First 15 | ForEach-Object { [ordered]@{ title = $_.Title; app = (Proc $_.Pid) } }) } }
    'tabs' { Done @{ tabs = @(TabList @(Tabs)) } }
    'tab_select' {
      $m = @(PickTabs @(Tabs))
      if (-not $m.Count) { Done @{ found = 0 } } else { SelectTab $m[0]; Done @{ found = $m.Count; title = $m[0].title } }
    }
    'tab_close' {
      $all = @(Tabs); $m = @(PickTabs $all)
      if (-not $m.Count) { Done @{ found = 0; closed = @() } }
      elseif ($m.Count -gt 1 -and -not $req.all) { Done @{ found = $m.Count; closed = @(); matches = @($m | ForEach-Object { $_.title }) } }
      else { $closed = @(); foreach ($t in ($m | Select-Object -First 25)) { CloseTab $t; $closed += $t.title }; Done @{ found = $m.Count; closed = $closed } }
    }
    'tab_new' {
      $b = [JarvisHands]::Windows() | Where-Object { $_.Cls -eq 'Chrome_WidgetWin_1' -and -not (& $isJarvis $_.Title) -and ((Proc $_.Pid) -match '^(chrome|msedge|brave)$') } | Select-Object -First 1
      if (-not $b) { Done @{ ok = $false; error = 'no browser window is open' } }
      else {
        [JarvisHands]::Focus($b.Handle); Combo 'ctrl+t'; Start-Sleep -Milliseconds 300
        if ($req.url) { [JarvisHands]::TypeText([string]$req.url + "`n") }
        Done @{ ok = $true }
      }
    }
    'focus' {
      $words = @(([string]$req.words).ToLower() -split '\s+' | Where-Object { $_.Length -gt 1 })
      $w = [JarvisHands]::Windows() | Where-Object { -not (& $isJarvis $_.Title) } | Where-Object { $tl = ($_.Title + ' ' + (Proc $_.Pid)).ToLower(); $words.Count -and -not ($words | Where-Object { -not $tl.Contains($_) }) } | Select-Object -First 1
      if ($w) { [JarvisHands]::Focus($w.Handle); Done @{ ok = $true; title = $w.Title } } else { Done @{ ok = $false } }
    }
    'keys' {
      if ($req.target) { $w = [JarvisHands]::Windows() | Where-Object { -not (& $isJarvis $_.Title) } | Select-Object -First 1; if ($w) { [JarvisHands]::Focus($w.Handle) } }
      Combo ([string]$req.keys); Done @{ ok = $true }
    }
    'type' {
      if ($req.target) { $w = [JarvisHands]::Windows() | Where-Object { -not (& $isJarvis $_.Title) } | Select-Object -First 1; if ($w) { [JarvisHands]::Focus($w.Handle) } }
      $fg = [JarvisHands]::GetForegroundWindow(); $fw = [JarvisHands]::Windows() | Where-Object { $_.Handle -eq $fg.ToInt64() } | Select-Object -First 1
      if ($fw -and (((Proc $fw.Pid) -match '^(powershell|pwsh|cmd|WindowsTerminal|regedit|mmc)$') -or $fw.Title -match 'PowerShell|Command Prompt|Terminal|Registry Editor')) { Done @{ ok = $false; error = 'I do not type into command windows' } }
      else { [JarvisHands]::TypeText([string]$req.text); Done @{ ok = $true } }
    }
    'click' { [JarvisHands]::Click([int]$req.x, [int]$req.y, [string]$req.button, [Math]::Max(1, [Math]::Min(2, [int]$req.count))); Done @{ ok = $true } }
    'scroll' { [JarvisHands]::Scroll([int]$req.x, [int]$req.y, [int]$req.notches); Done @{ ok = $true } }
    'look' { Done (Look) }
    default { Done @{ error = 'unknown op' } }
  }
} catch { Done @{ error = ($_.Exception.Message -replace "[`r`n`t]", ' ') } }
