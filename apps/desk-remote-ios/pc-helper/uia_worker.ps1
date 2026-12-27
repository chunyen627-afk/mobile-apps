# UI Automation worker for desk_remote_helper.py: one long-lived PowerShell process that reads one
# JSON command per line on stdin and answers one JSON line on stdout.
# ASCII only: every UI string (button names and so on) arrives in the commands, and both
# directions escape non-ASCII characters as \uXXXX, so console code pages never matter.
# It only touches the Claude and Codex desktop windows, and before any keystroke it checks that
# the right window is in the foreground and that the expected conversation is open.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DeskWin {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr hWnd, uint flags);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool attach);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr hWnd, bool altTab);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder s, int n);
  // Hidden Chromium top-level windows of these processes with this title (closed to the tray).
  // Claude's main window: "Claude", or from Claude 19.28 "<conversation> \u2014 Claude".
  public static bool IsClaudeTitle(string t) { return t == "Claude" || t.EndsWith(" \u2014 Claude"); }
  public static System.Collections.Generic.List<IntPtr> HiddenTitled(uint[] pids, string title) {
    var found = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => {
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (Array.IndexOf(pids, pid) >= 0 && !IsWindowVisible(h)) {
        var c = new System.Text.StringBuilder(256); GetClassName(h, c, 256);
        var t = new System.Text.StringBuilder(256); GetWindowText(h, t, 256);
        if (c.ToString() == "Chrome_WidgetWin_1" && (t.ToString() == title || (title == "Claude" && IsClaudeTitle(t.ToString())))) found.Add(h);
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  // Visible, not minimized, titled top-level windows of this process other than `main` (the
  // app's own second window or quick-entry box over its main window).
  public static System.Collections.Generic.List<IntPtr> OtherWindows(uint pid, IntPtr main) {
    var found = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => {
      uint owner; GetWindowThreadProcessId(h, out owner);
      if (owner == pid && h != main && IsWindowVisible(h) && !IsIconic(h)) {
        var t = new System.Text.StringBuilder(256); GetWindowText(h, t, 256);
        if (t.Length > 0) found.Add(h);
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  // A standard dialog's (#32770) buttons and texts are child windows that managed UI Automation
  // reports only as unnamed panes (a message box, 10/29): read them as windows instead.
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);
  public static System.Collections.Generic.List<IntPtr> Children(IntPtr parent, string cls) {
    var found = new System.Collections.Generic.List<IntPtr>();
    EnumChildWindows(parent, (h, l) => {
      var c = new System.Text.StringBuilder(64); GetClassName(h, c, 64);
      if (c.ToString() == cls && IsWindowVisible(h)) found.Add(h);
      return true;
    }, IntPtr.Zero);
    return found;
  }
  // Visible standard dialogs, owned ones included: UI Automation lists a dialog owned by an app
  // window under that window, not on the desktop (Claude's "still working" question, 10/30).
  public static System.Collections.Generic.List<IntPtr> VisibleDialogs() {
    var found = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => {
      var c = new System.Text.StringBuilder(64); GetClassName(h, c, 64);
      if (c.ToString() == "#32770" && IsWindowVisible(h)) found.Add(h);
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static string Text(IntPtr hWnd) {
    var t = new System.Text.StringBuilder(1024); GetWindowText(hWnd, t, 1024);
    return t.ToString().Replace("&", "").Trim();
  }
  // What a click on the dialog's button sends to the dialog: WM_COMMAND with BN_CLICKED.
  public static void Press(IntPtr button) {
    SendMessage(GetParent(button), 0x0111, (IntPtr)(GetDlgCtrlID(button) & 0xFFFF), button);
  }
  [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [DllImport("advapi32.dll", SetLastError = true)] public static extern bool OpenProcessToken(IntPtr h, uint access, out IntPtr token);
  [DllImport("advapi32.dll", SetLastError = true)] public static extern bool GetTokenInformation(IntPtr token, int cls, IntPtr info, uint len, out uint ret);
  [DllImport("advapi32.dll")] public static extern IntPtr GetSidSubAuthorityCount(IntPtr sid);
  [DllImport("advapi32.dll")] public static extern IntPtr GetSidSubAuthority(IntPtr sid, uint index);
  // The process's integrity level (0x3000 = high, an administrator); -1 when the process cannot be
  // opened at all, -2 when its token refuses this user (an administrator's or the system's).
  public static int Integrity(uint pid) {
    IntPtr h = OpenProcess(0x1000, false, pid);
    if (h == IntPtr.Zero) return -1;
    IntPtr tok;
    if (!OpenProcessToken(h, 8, out tok)) { CloseHandle(h); return -2; }
    int level = -1;
    uint len;
    GetTokenInformation(tok, 25, IntPtr.Zero, 0, out len);
    if (len > 0) {
      IntPtr buf = System.Runtime.InteropServices.Marshal.AllocHGlobal((int)len);
      if (GetTokenInformation(tok, 25, buf, len, out len)) {
        IntPtr sid = System.Runtime.InteropServices.Marshal.ReadIntPtr(buf);
        byte count = System.Runtime.InteropServices.Marshal.ReadByte(GetSidSubAuthorityCount(sid));
        level = System.Runtime.InteropServices.Marshal.ReadInt32(GetSidSubAuthority(sid, (uint)(count - 1)));
      }
      System.Runtime.InteropServices.Marshal.FreeHGlobal(buf);
    }
    CloseHandle(tok); CloseHandle(h);
    return level;
  }
  public static bool IsElevated(uint pid) { int l = Integrity(pid); return l == -2 || l >= 0x3000; }
}
"@
$AE = [System.Windows.Automation.AutomationElement]
$Tree = [System.Windows.Automation.TreeScope]
$CT = [System.Windows.Automation.ControlType]

function Out-Json($obj) {
  $json = $obj | ConvertTo-Json -Compress -Depth 6
  $json = [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
  [Console]::Out.WriteLine($json)
  [Console]::Out.Flush()
}

# A failure after the target window was brought up names any other program covering it.
function Fail($code, $message) {
  if ($script:Target -and "$message" -notmatch 'in front: ') {
    $cover = Covered-By $script:Target
    if ($cover) { $message = "$message; in front: $cover" }
  }
  throw "DESK:$code`:$message"
}

# Claude 19.28 (2026-12-18) titles its main window with the open conversation, "<title> - Claude"
# with an em dash; earlier versions just "Claude". Both are the main window.
function Is-ClaudeTitle($name) {
  return [DeskWin]::IsClaudeTitle("$name")
}

function Find-Window($app) {
  foreach ($w in $AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    try { $p = Get-Process -Id $w.Current.ProcessId -ErrorAction Stop } catch { continue }
    $path = "$($p.Path)".ToLower()
    if ($app -eq 'claude' -and $path -like '*\windowsapps\claude_*\claude.exe' -and (Is-ClaudeTitle $w.Current.Name)) { return $w }
    if ($app -eq 'codex' -and $p.ProcessName -eq 'ChatGPT') { return $w }
  }
  return $null
}

# Claude closed to the tray still answers UI Automation (home PC, 10/28): enough to read its
# usage button, and nothing else is done with that window.
function Find-HiddenWindow($app) {
  if ($app -ne 'claude') { return $null }
  $pids = @(Get-Process claude -ErrorAction SilentlyContinue |
    Where-Object { "$($_.Path)".ToLower() -like '*\windowsapps\claude_*\claude.exe' } | ForEach-Object { [uint32]$_.Id })
  if (-not $pids) { return $null }
  foreach ($h in [DeskWin]::HiddenTitled([uint32[]]$pids, 'Claude')) {
    try { return $AE::FromHandle($h) } catch { }
  }
  return $null
}

function Need-Window($app) {
  $w = Find-Window $app
  if (-not $w) { Fail 'app-not-running' 'window not found' }
  return $w
}

function Get-Docs($w) {
  $cond = New-Object System.Windows.Automation.PropertyCondition($AE::AutomationIdProperty, 'RootWebArea')
  return @($w.FindAll($Tree::Descendants, $cond) | ForEach-Object { $_.Current.Name } | Where-Object { $_ })
}

function Find-ByName($root, $type, $name) {
  $cond = New-Object System.Windows.Automation.AndCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $type)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)))
  return $root.FindFirst($Tree::Descendants, $cond)
}

# The one page whose title is $doc; with no title, the window itself.
function Need-Doc($w, $doc) {
  if (-not $doc) { return $w }
  $cond = New-Object System.Windows.Automation.PropertyCondition($AE::AutomationIdProperty, 'RootWebArea')
  $hits = @($w.FindAll($Tree::Descendants, $cond) | Where-Object { $_.Current.Name -eq $doc })
  if ($hits.Count -ne 1) { Fail 'title-mismatch' ("open: " + ((Get-Docs $w) -join ' | ')) }
  return $hits[0]
}

# Text in a message box, when the box exposes it; $null when it cannot be read.
function Box-Text($edit) {
  $p = $null
  if ($edit.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { return $p.Current.Value }
  if ($edit.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$p)) { return $p.DocumentRange.GetText(20000) }
  return $null
}

function Same-Element($a, $b) {
  return [System.Windows.Automation.Automation]::Compare($a.GetRuntimeId(), $b.GetRuntimeId())
}

function Invoke-Element($e) {
  $p = $null
  if ($e.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); return $true }
  return $false
}

# The permission block: the container around the deny button, with its texts and buttons.
function Get-Prompt($w, $s) {
  $deny = Find-ByName $w $CT::Button $s.deny
  if (-not $deny) { return $null }
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $box = $deny
  for ($i = 0; $i -lt 5; $i++) {
    $parent = $walker.GetParent($box)
    if (-not $parent) { break }
    $box = $parent
    $texts = @($box.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text))) |
      ForEach-Object { $_.Current.Name.Trim() } | Where-Object { $_ })
    if ($texts.Count -ge 1) { break }
  }
  # Codex's computer-use approval ("allow ChatGPT to use systempropertiesadvanced?", home PC 11/19)
  # puts its buttons in a row of their own and its words in the element just before that row,
  # both straight in the transcript: the climb above ends at the whole conversation (the phone
  # showed the transcript as the question). There, the row's previous element is the question.
  if ($texts.Count -gt 12) {
    $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $row = $raw.GetParent($deny)
    $card = if ($row) { $raw.GetPreviousSibling($row) } else { $null }
    if ($card) {
      $near = @($card.FindAll($Tree::Subtree, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text))) |
        ForEach-Object { $_.Current.Name.Trim() } | Where-Object { $_ })
      if ($near.Count -ge 1 -and $near.Count -le 12) {
        $texts = $near
        $box = $row
      }
    }
  }
  $buttons = @($box.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button))) |
    ForEach-Object { $_.Current.Name } | Where-Object { $_ })
  return @{ text = ($texts -join "`n"); buttons = $buttons }
}

function Window-Pid($h) {
  $owner = [uint32]0
  $null = [DeskWin]::GetWindowThreadProcessId($h, [ref]$owner)
  return $owner
}

function Pid-Name($id) {
  try { return (Get-Process -Id $id -ErrorAction Stop).ProcessName } catch { return 'unknown' }
}

# A screen saver owns the input desktop ("Screen-saver"), so no window is in front and none can
# come there (home PC 11/22 01:25: blank scrnsave.scr after 5 idle minutes, every phone message
# "in front: none"). One without a password ends at the first input anyway; ending it here does
# what moving the mouse would. A secure one leads to the lock screen, so it is left alone.
function Wake-Screen {
  if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]::Zero) { return $false }
  foreach ($key in @('HKCU:\Control Panel\Desktop', 'HKCU:\Software\Policies\Microsoft\Windows\Control Panel\Desktop')) {
    try { if ("$((Get-ItemProperty $key -ErrorAction Stop).ScreenSaverIsSecure)" -eq '1') { return $false } } catch { }
  }
  $mine = [Diagnostics.Process]::GetCurrentProcess().SessionId
  $savers = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*.scr' -and $_.SessionId -eq $mine })
  if (-not $savers.Count) { return $false }
  foreach ($saver in $savers) { try { $saver.Kill() } catch { } }
  for ($i = 0; $i -lt 15 -and [DeskWin]::GetForegroundWindow() -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 200 }
  $script:FrontHow = 'screen saver ended'
  return $true
}

# Windows turns the display off after the power plan's idle time, and Chromium then stops drawing
# its windows: Codex's model menu stayed shut after Expand (home PC 12/9, idle over an hour, the
# window in front), and the same Expand opened it once the display was back. A mouse move of zero
# turns the display on as a nudge of the mouse would; ES_DISPLAY_REQUIRED resets its idle timer.
function Wake-Display {
  $null = [DeskWin]::SetThreadExecutionState([uint32]2)  # ES_DISPLAY_REQUIRED
  [DeskWin]::mouse_event(1, 0, 0, 0, [UIntPtr]::Zero)  # MOUSEEVENTF_MOVE by 0
  Start-Sleep -Milliseconds 1500
}

# Expands $p (a menu button's ExpandCollapse) and waits for $name; when it does not come, wakes
# the display (above) and waits again: the open asked for may finish then, else it is asked once
# more. $null when the menu never showed it.
function Open-PatternMenu($w, $p, $type, $name, $tries) {
  $p.Expand()
  $hit = Wait-Named $w $type $name $tries
  if ($hit) { return $hit }
  Wake-Display
  $hit = Wait-Named $w $type $name 8
  if ($hit) { return $hit }
  try { if (("" + $p.Current.ExpandCollapseState) -ne 'Expanded') { $p.Expand() } } catch { }
  return Wait-Named $w $type $name $tries
}

# Every way Windows lets a background program take the foreground, in order; returns the one that
# worked, or $null. A full-screen game refused the first two (home PC 11/14, PBZ), and the user's
# rule is that the desktop app always comes to the top, whatever runs. $keepPid: never send Alt
# while that process is in front (a lone Alt reaching an Electron app opens its menu bar, which
# then swallowed the paste and the click, found live); $mayMinimize: the last resort minimizes the
# window in front, which Restore-Front brings back afterwards.
function Force-Front($hwnd, $keepPid, [bool]$mayMinimize) {
  $null = Wake-Screen
  if ([DeskWin]::IsIconic($hwnd)) { [DeskWin]::ShowWindow($hwnd, 9) | Out-Null }  # SW_RESTORE
  elseif (-not [DeskWin]::IsWindowVisible($hwnd)) { [DeskWin]::ShowWindow($hwnd, 5) | Out-Null }  # SW_SHOW
  if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return 'already' }
  [DeskWin]::SetForegroundWindow($hwnd) | Out-Null
  Start-Sleep -Milliseconds 300
  if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return 'plain' }
  # Share the input state of the window in front, which Windows then lets hand over the foreground.
  $front = [DeskWin]::GetForegroundWindow()
  $owner = [uint32]0
  $thread = [DeskWin]::GetWindowThreadProcessId($front, [ref]$owner)
  $me = [DeskWin]::GetCurrentThreadId()
  if ($thread -and $thread -ne $me -and [DeskWin]::AttachThreadInput($me, $thread, $true)) {
    try {
      [DeskWin]::BringWindowToTop($hwnd) | Out-Null
      [DeskWin]::SetForegroundWindow($hwnd) | Out-Null
    } finally { [DeskWin]::AttachThreadInput($me, $thread, $false) | Out-Null }
    Start-Sleep -Milliseconds 300
    if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return 'attach' }
  }
  # A key press from this program lifts Windows' foreground lock. Alt goes to the window in front
  # (the game), both down and up before the switch, so the target never sees it.
  $front = [DeskWin]::GetForegroundWindow()
  if ($front -ne [IntPtr]::Zero -and (Window-Pid $front) -ne $keepPid) {
    [DeskWin]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    [DeskWin]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [DeskWin]::SetForegroundWindow($hwnd) | Out-Null
    Start-Sleep -Milliseconds 300
    if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return 'alt' }
  }
  # What Alt+Tab itself uses.
  [DeskWin]::SwitchToThisWindow($hwnd, $true)
  Start-Sleep -Milliseconds 400
  if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return 'switch' }
  if ($mayMinimize) {
    $front = [DeskWin]::GetForegroundWindow()
    $owner = Window-Pid $front
    $name = Pid-Name $owner
    if ($front -ne [IntPtr]::Zero -and $owner -ne $keepPid -and @('explorer', 'LockApp', 'consent') -notcontains $name) {
      [DeskWin]::ShowWindow($front, 6) | Out-Null  # SW_MINIMIZE
      $script:Minimized = $front
      Start-Sleep -Milliseconds 800
      [DeskWin]::SetForegroundWindow($hwnd) | Out-Null
      Start-Sleep -Milliseconds 300
      if ([DeskWin]::GetForegroundWindow() -ne $hwnd) {
        [DeskWin]::SwitchToThisWindow($hwnd, $true)
        Start-Sleep -Milliseconds 400
      }
      if ([DeskWin]::GetForegroundWindow() -eq $hwnd) { return "minimized $name" }
    }
  }
  return $null
}

# Back to the window that was in front before the action (a minimized game restored first).
function Restore-Front($before) {
  if ($script:Minimized) {
    [DeskWin]::ShowWindow($script:Minimized, 9) | Out-Null  # SW_RESTORE
    $script:Minimized = $null
  }
  if ($before -ne [IntPtr]::Zero -and [DeskWin]::IsWindowVisible($before) -and [DeskWin]::GetForegroundWindow() -ne $before) {
    $null = Force-Front $before $script:TargetPid $false
  }
}

# The program whose window is actually on top at the middle of $w, when it is another one (a
# window can be the foreground and still be covered, so the paste goes nowhere).
function Covered-By($w) {
  try {
    $r = $w.Current.BoundingRectangle
    $p = New-Object DeskWin+POINT
    $p.X = [int]($r.X + $r.Width / 2); $p.Y = [int]($r.Y + $r.Height / 2)
    $top = [DeskWin]::GetAncestor([DeskWin]::WindowFromPoint($p), 2)  # GA_ROOT
    if ($top -eq [IntPtr]::Zero) { return $null }
    $owner = Window-Pid $top
    if ($owner -eq [uint32]$w.Current.ProcessId) { return $null }
    return Pid-Name $owner
  } catch { return $null }
}

function Bring-Front($w) {
  $hwnd = [IntPtr]$w.Current.NativeWindowHandle
  $script:Target = $w
  $script:TargetPid = [uint32]$w.Current.ProcessId
  $how = Force-Front $hwnd $script:TargetPid $true
  if ($how) {
    if ($how -ne 'already') { $script:FrontHow = $how }
    return
  }
  # Name what is in front, so the phone can say what blocked it.
  $front = [DeskWin]::GetForegroundWindow()
  $owner = [uint32]0
  $null = [DeskWin]::GetWindowThreadProcessId($front, [ref]$owner)
  $name = 'none'
  if ($front -ne [IntPtr]::Zero) {
    $name = 'unknown'
    try { $name = (Get-Process -Id $owner -ErrorAction Stop).ProcessName } catch { }
    if ($owner -eq [uint32]$w.Current.ProcessId) { $name = 'same-app' }
  }
  Fail 'focus-failed' "could not bring the window to the front; in front: $name"
}

function Save-Clipboard {
  $saved = @{}
  $data = [System.Windows.Forms.Clipboard]::GetDataObject()
  if (-not $data) { return $saved }
  $kept = @('UnicodeText', 'Text', 'Rich Text Format', 'HTML Format', 'Bitmap', 'FileDrop')
  # Handles (metafiles, palettes) and OLE storage cannot be put back as they were.
  $never = @('EnhancedMetafile', 'MetaFilePict', 'Palette', 'Embed Source', 'Link Source', 'Ole Private Data')
  $formats = @($data.GetFormats($false))
  foreach ($f in $formats) {
    if ($kept -contains $f) { $saved[$f] = $data.GetData($f); continue }
    if ($never -contains $f) { continue }
    # Any other format whose data is plain bytes or text is kept too: a picture copied as 'PNG'
    # only (home PC 11/21: a phone message was refused while one was on the clipboard).
    try {
      $value = $data.GetData($f)
      if ($value -is [System.IO.MemoryStream] -or $value -is [string] -or $value -is [System.Drawing.Image]) { $saved[$f] = $value }
    } catch { }
  }
  $saved['__unsafe'] = ($formats.Count -gt 0 -and $saved.Count -eq 0)
  return $saved
}

function Restore-Clipboard($saved) {
  $obj = New-Object System.Windows.Forms.DataObject
  $any = $false
  foreach ($k in $saved.Keys) {
    if ($k -ne '__unsafe' -and $null -ne $saved[$k]) { $obj.SetData($k, $saved[$k]); $any = $true }
  }
  if ($any) { [System.Windows.Forms.Clipboard]::SetDataObject($obj, $true) } else { [System.Windows.Forms.Clipboard]::Clear() }
}

# An image plus the same keep-it-private formats as Set-PrivateText.
function Set-PrivateImage($image) {
  $obj = New-Object System.Windows.Forms.DataObject
  $obj.SetImage($image)
  $obj.SetData('ExcludeClipboardContentFromMonitorProcessing', (New-Object System.IO.MemoryStream (, [byte[]](0))))
  $obj.SetData('CanIncludeInClipboardHistory', (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
  $obj.SetData('CanUploadToCloudClipboard', (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
  [System.Windows.Forms.Clipboard]::SetDataObject($obj, $true)
}

# Text plus the formats that keep it out of clipboard history and cloud clipboard.
function Set-PrivateText($text) {
  $obj = New-Object System.Windows.Forms.DataObject
  $obj.SetData('UnicodeText', $text)
  $obj.SetData('ExcludeClipboardContentFromMonitorProcessing', (New-Object System.IO.MemoryStream (, [byte[]](0))))
  $obj.SetData('CanIncludeInClipboardHistory', (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
  $obj.SetData('CanUploadToCloudClipboard', (New-Object System.IO.MemoryStream (, [byte[]](0, 0, 0, 0))))
  [System.Windows.Forms.Clipboard]::SetDataObject($obj, $true)
}

# Puts the keyboard focus in the message box, trying for about two seconds: one try was not enough
# (home PC 12/28: the box did not take it, the same send went through 18 seconds later). Each
# further try brings the window back to the front if it left it and looks the box up again in
# $scope, the same page. Returns the box that has the focus, or nothing.
function Focus-Box($w, $scope, $edit, $editName) {
  for ($try = 0; $try -lt 5; $try++) {
    if ($try -gt 0) {
      Start-Sleep -Milliseconds 150
      if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) { Bring-Front $w }
      try { $again = Find-ByName $scope $CT::Edit $editName } catch { $again = $null }
      if ($again) { $edit = $again }
    }
    try {
      $edit.SetFocus()
      Start-Sleep -Milliseconds 300
      if ($edit.Current.HasKeyboardFocus) { return $edit }
    } catch { }
  }
  return $null
}

# Pastes into the message box of $scope (the expected page) and presses Enter only after the box
# reads back the pasted text, when it can be read at all. A box found elsewhere in the window
# (a page still being replaced after a switch) is never used.
function Paste-Send($w, $scope, $editName, $text, $imagePaths = @()) {
  $edit = Find-ByName $scope $CT::Edit $editName
  if (-not $edit) { Fail 'no-prompt-box' 'the message box is not on screen (a question may be pending)' }
  $saved = Save-Clipboard
  if ($saved['__unsafe']) { Fail 'clipboard-unsafe' 'the clipboard holds data that cannot be restored' }
  $before = [DeskWin]::GetForegroundWindow()
  $probe = (($text -replace '\s', '')).Substring(0, [Math]::Min(12, ($text -replace '\s', '').Length))
  try {
    Bring-Front $w
    $edit = Focus-Box $w $scope $edit $editName
    if (-not $edit) { Fail 'focus-failed' 'the message box did not take focus' }
    # An empty Codex box reads back its placeholder, which is also its name (found live 10/27).
    # Unsent text already there is replaced: the phone's message always wins (the user's rule
    # 10/31; before that the send stopped with box-not-empty).
    $replaced = $null
    $already = Box-Text $edit
    if ($already -and $already.Trim() -and $already.Trim() -ne $editName.Trim()) {
      $replaced = $already.Trim()
      [System.Windows.Forms.SendKeys]::SendWait('^a{DEL}')
      Start-Sleep -Milliseconds 300
      $still = Box-Text $edit
      if ($still -and $still.Trim() -and $still.Trim() -ne $editName.Trim()) {
        Fail 'box-not-empty' 'the unsent text in the message box could not be cleared'
      }
    }
    $imagePaths = @($imagePaths | Where-Object { $_ })
    if ($imagePaths) {
      # Photos from the phone: each pasted as a bitmap first; the app attaches them to the message.
      Add-Type -AssemblyName System.Drawing
      foreach ($imagePath in $imagePaths) {
        $image = [System.Drawing.Image]::FromFile($imagePath)
        try { Set-PrivateImage $image } finally { $image.Dispose() }
        [System.Windows.Forms.SendKeys]::SendWait('^v')
        Start-Sleep -Milliseconds 1500
        if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) {
          # Someone at the PC clicked another window while the photo went in (home PC 11/23 22:46,
          # Chrome): the paste went to the app (it was in front, its box focused, right before), so
          # the window is brought back once and the send goes on; only if it stays away does it stop.
          Bring-Front $w
          $edit.SetFocus()
          Start-Sleep -Milliseconds 300
          if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) { Fail 'focus-failed' 'focus moved after pasting the image' }
        }
      }
      if (-not $text.Trim()) {
        [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
        Start-Sleep -Milliseconds 300
        return
      }
      # Codex lost the text pasted right after three photos (home PC 11/14: the box still read its
      # placeholder): the photos can take the keyboard focus off the box. Back to the box first.
      $edit.SetFocus()
      Start-Sleep -Milliseconds 500
    }
    # The text is pasted once more only while the box still reads empty (its placeholder or
    # nothing), so it can never be doubled.
    $now = $null
    for ($try = 0; $try -lt 2; $try++) {
      if ($try -gt 0) {
        $empty = (-not $now) -or (-not $now.Trim()) -or ($now.Trim() -eq $editName.Trim())
        if (-not $empty) { break }
        $edit.SetFocus()
        Start-Sleep -Milliseconds 500
      }
      Set-PrivateText $text
      [System.Windows.Forms.SendKeys]::SendWait('^v')
      Start-Sleep -Milliseconds 500
      if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) { Fail 'focus-failed' 'focus moved before sending' }
      # The page reports the box's text a little later than it shows it: read for up to 2 s.
      for ($i = 0; $i -lt 8; $i++) {
        $now = Box-Text $edit
        if ($null -eq $now -or ($now -replace '\s', '').Contains($probe)) { break }
        Start-Sleep -Milliseconds 250
      }
      if ($null -eq $now -or ($now -replace '\s', '').Contains($probe)) { break }
    }
    if ($null -ne $now -and -not (($now -replace '\s', '').Contains($probe))) {
      [System.Windows.Forms.SendKeys]::SendWait('^a{DEL}')
      $seen = ($now -replace '\s', ' ')
      $code = if ($imagePaths) { 'paste-failed-photos' } else { 'paste-failed' }
      Fail $code ("the box reads " + $seen.Length + " chars: " + $seen.Substring(0, [Math]::Min(30, $seen.Length)))
    }
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    Start-Sleep -Milliseconds 300
    return $replaced
  } finally {
    Restore-Clipboard $saved
    Restore-Front $before
  }
}

# The self-check (11/15, the user: "desktop app updates must not stop sending from the phone"):
# what sending needs, tried without sending. A test line is pasted into the message box the way
# Paste-Send does it, read back, and cleared; an unsent draft already there is put back. Every key
# goes only while the app's own window is in front, so nothing else is typed into.
function Probe-Typing($w, $edit, $editName, $text) {
  $out = [ordered]@{ ok = $false; focus = $false; readBack = $false; cleared = $false }
  $saved = Save-Clipboard
  if ($saved['__unsafe']) { $out.error = 'clipboard-unsafe'; return $out }
  $before = [DeskWin]::GetForegroundWindow()
  $hwnd = [IntPtr]$w.Current.NativeWindowHandle
  try {
    Bring-Front $w
    $box = Focus-Box $w $w $edit $editName
    if ($box) { $edit = $box }
    $out.focus = [bool]$box
    if (-not $out.focus -or [DeskWin]::GetForegroundWindow() -ne $hwnd) { $out.error = 'focus-failed'; return $out }
    $draft = Box-Text $edit
    if ($draft -and $draft.Trim() -and $draft.Trim() -ne $editName.Trim()) { $out.draft = $true } else { $draft = $null }
    if ($draft) {
      [System.Windows.Forms.SendKeys]::SendWait('^a{DEL}')
      Start-Sleep -Milliseconds 300
    }
    if ([DeskWin]::GetForegroundWindow() -ne $hwnd) { $out.error = 'focus-moved'; return $out }
    Set-PrivateText $text
    [System.Windows.Forms.SendKeys]::SendWait('^v')
    $probe = ($text -replace '\s', '')
    $seen = $null
    for ($i = 0; $i -lt 10; $i++) {
      Start-Sleep -Milliseconds 250
      $seen = Box-Text $edit
      if ($seen -and ($seen -replace '\s', '').Contains($probe)) { break }
    }
    $out.readBack = [bool]($seen -and ($seen -replace '\s', '').Contains($probe))
    for ($try = 0; $try -lt 2; $try++) {
      if ([DeskWin]::GetForegroundWindow() -ne $hwnd) { $out.error = 'focus-moved'; break }
      [System.Windows.Forms.SendKeys]::SendWait('^a{DEL}')
      Start-Sleep -Milliseconds 400
      $after = Box-Text $edit
      $out.cleared = (-not $after) -or (-not $after.Trim()) -or ($after.Trim() -eq $editName.Trim())
      if ($out.cleared) { break }
    }
    if ($draft -and $out.cleared -and [DeskWin]::GetForegroundWindow() -eq $hwnd) {
      Set-PrivateText $draft
      [System.Windows.Forms.SendKeys]::SendWait('^v')
      Start-Sleep -Milliseconds 500
      $back = Box-Text $edit
      $out.draftBack = [bool]($back -and $back.Trim() -eq $draft.Trim())
    }
    $out.ok = $out.readBack -and $out.cleared
    return $out
  } finally {
    Restore-Clipboard $saved
    Restore-Front $before
  }
}

# The model menu's choices, opened and closed without picking (Codex: model button -> the
# select-model item -> radio buttons; Claude: a click on its model button -> radio buttons).
function Probe-ModelMenu($w, $s, $app, $button) {
  $before = [DeskWin]::GetForegroundWindow()
  $name = $button.Current.Name
  $names = @()
  try {
    Bring-Front $w
    if ($app -eq 'codex') {
      $p = $null
      if (-not $button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { return @{ error = 'the model button does not expand' } }
      $item = Open-PatternMenu $w $p $CT::MenuItem $s.model_menu_item 20
      if (-not $item) {
        # Codex opens this menu only while its window is in front. A window that took the front
        # back (a game) is not a changed app: reported as focus-moved, which the self-check counts
        # as not tested.
        $hwnd = [IntPtr]$w.Current.NativeWindowHandle
        $fg = [DeskWin]::GetForegroundWindow()
        if ($fg -ne $hwnd) { return @{ error = ('focus-moved: the model menu did not open; in front: ' + (Pid-Name (Window-Pid $fg))) } }
        return @{ error = 'the model menu did not open' }
      }
      if (-not (Invoke-Element $item)) { return @{ error = 'the model item could not be pressed' } }
    } else {
      Click-Element $w $button 'the model button'
    }
    for ($i = 0; $i -lt 16; $i++) {
      Start-Sleep -Milliseconds 250
      $names = @(Radio-Names $w | Where-Object { $_ })
      if ($names.Count) { break }
    }
    return @{ models = $names }
  } finally {
    Start-Sleep -Milliseconds 200
    if ($s.effort_menu) { Collapse-Named $w $s.effort_menu }
    Close-Claude-Menus $w
    $again = Prefixed-Button $w $s.model_prefix
    if ($again -and $again.Current.Name -ne $name) { Close-Claude-Menus $w }
    Restore-Front $before
  }
}

function Menu-Item($w, $name) {
  for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Milliseconds 250
    $item = Find-ByName $w $CT::MenuItem $name
    if ($item) { return $item }
  }
  return $null
}

# Claude keeps "allow once" in a dropdown that only a real click opens (its ExpandCollapse
# reports success without opening, Invoke is missing, and keys were not reliable). One click
# on the dropdown's centre, only when Claude's window is the top window at that point (Chromium
# reports only unnamed groups there, so the element itself cannot be checked); then the menu
# item is invoked.
# One real click on the centre of $e, only when $w (or a popup of the same app, such as a menu)
# is the top window at that point.
function Click-Element($w, $e, $what) {
  $r = $e.Current.BoundingRectangle
  if ($r.IsEmpty -or $r.Width -lt 2) { Fail 'menu-failed' "$what has no position on screen" }
  Click-Point $w ($r.X + $r.Width / 2) ($r.Y + $r.Height / 2) $what
}

# One left click at a screen point that must belong to $w (or another window of its process).
function Click-Point($w, $x, $y, $what) {
  $pt = New-Object DeskWin+POINT
  $pt.X = [int]$x; $pt.Y = [int]$y
  $top = [DeskWin]::GetAncestor([DeskWin]::WindowFromPoint($pt), 2)  # GA_ROOT
  if ($top -ne [IntPtr]$w.Current.NativeWindowHandle) {
    $owner = [uint32]0
    $null = [DeskWin]::GetWindowThreadProcessId($top, [ref]$owner)
    if ($owner -ne [uint32]$w.Current.ProcessId) { Fail 'focus-failed' "another window covers $what" }
  }
  [DeskWin]::SetCursorPos($pt.X, $pt.Y) | Out-Null
  [DeskWin]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [DeskWin]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
}

# Claude 3.6556 shows "allow once" as a button of its own (checked live 10/27); earlier builds
# kept it in the "more allow options" dropdown. Prefer the button: Invoke, else one checked click.
# Without it, open the dropdown with one checked click and invoke its menu item.
# Gone only when neither deny nor allow once is found for 1.25 s in a row: Chromium's tree can
# miss an element for one read, and a single miss passed an invoke that did nothing (home PC
# 11/22: Claude's browser approval card "allow Claude on <site>", four phone taps "answered" while
# the question stayed).
function Prompt-Gone($w, $s, $seconds) {
  $missing = 0
  for ($i = 0; $i -lt ($seconds * 4 + 5); $i++) {
    Start-Sleep -Milliseconds 250
    if ((Find-ByName $w $CT::Button $s.deny) -or (Find-ByName $w $CT::Button $s.allow_once)) { $missing = 0; continue }
    $missing++
    if ($missing -ge 5) { return $true }
  }
  return $false
}

function Claude-AllowOnce($w, $s) {
  $direct = Find-ByName $w $CT::Button $s.allow_once
  # Invoke can report success without doing anything (found live 10/27): only a question that
  # goes away counts; otherwise fall through to one checked click.
  if ($direct -and (Invoke-Element $direct) -and (Prompt-Gone $w $s 3)) { return 'invoke' }
  $direct = Find-ByName $w $CT::Button $s.allow_once
  $more = Find-ByName $w $CT::Button $s.more_allow
  if (-not $direct -and -not $more) { Fail 'prompt-changed' 'no allow button is on screen' }
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  $how = $null
  try {
    Bring-Front $w
    if ($direct) {
      # Left part of the button: the browser approval card puts a "Ctrl Enter" badge on its right
      # half (a click 30 px from the left edge answered it live 11/22).
      $e = Find-ByName $w $CT::Button $s.allow_once
      if (-not $e) { Fail 'prompt-changed' 'the allow button went away' }
      $r = $e.Current.BoundingRectangle
      if ($r.IsEmpty -or $r.Width -lt 2) { Fail 'menu-failed' 'the allow button has no position on screen' }
      Click-Point $w ($r.X + [Math]::Min($r.Width / 2, 30)) ($r.Y + $r.Height / 2) 'the allow button'
      if (-not (Prompt-Gone $w $s 4)) { Fail 'still-asking' 'the question is still on screen after the click' }
      return 'click'
    }
    Click-Element $w (Find-ByName $w $CT::Button $s.more_allow) 'the allow menu'
    if (Menu-Item $w $s.allow_once) { $how = 'menu click' }
    if (-not $how) {
      $menus = @($w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::MenuItem))) |
        ForEach-Object { $_.Current.Name })
      [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
      Fail 'menu-failed' ("the allow menu did not open; menu items: " + ($menus -join ' | ') + "; fg=" + ([DeskWin]::GetForegroundWindow() -eq [IntPtr]$w.Current.NativeWindowHandle))
    }
    $item = Menu-Item $w $s.allow_once
    if (-not (Invoke-Element $item)) { Fail 'menu-failed' 'allow once could not be invoked' }
    return $how
  } finally {
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# The card of one option question: the Group whose name starts with the question's text
# (Claude 3.6556 puts the options, "other", "skip" and "submit" inside it; read live 10/27).
function Find-QuestionCard($scope, $question) {
  $prefix = ($question -replace '\s', '')
  $prefix = $prefix.Substring(0, [Math]::Min(15, $prefix.Length))
  $groups = $scope.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Group)))
  foreach ($g in $groups) {
    if (($g.Current.Name -replace '\s', '').StartsWith($prefix)) { return $g }
  }
  return $null
}

# The controls an option can be: a toggle button, or a check box / radio button (Claude 19.39's
# multiple-choice card, office 12/22: "option not on screen" with every label right).
# Toggle buttons when the card has any (a single choice, which may also hold hidden inputs of
# the same names), otherwise its check boxes and radio buttons.
function Option-Controls($card) {
  $buttons = @($card.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button))) |
    Where-Object { $null -ne (Is-On $_) })
  if ($buttons.Count) { return $buttons }
  $cond = New-Object System.Windows.Automation.OrCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::CheckBox)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::RadioButton)))
  return @($card.FindAll($Tree::Descendants, $cond))
}

# What the card holds, for the log when an option is not found.
function Card-Names($card) {
  $names = @()
  try {
    foreach ($e in $card.FindAll($Tree::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $c = $e.Current
      if (-not $c.Name) { continue }
      $names += (($c.ControlType.ProgrammaticName -replace 'ControlType\.', '') + ':' + $c.Name)
    }
  } catch { return '' }   # the card left the page
  $text = $names -join ' | '
  return $text.Substring(0, [Math]::Min(600, $text.Length))
}

# An option button is named "<label> <description>" or just "<label>".
function Find-Option($card, $label) {
  $buttons = Option-Controls $card
  foreach ($b in $buttons) {
    $n = $b.Current.Name
    if ($n -eq $label -or $n.StartsWith("$label ")) { return $b }
  }
  return $null
}

function Is-On($button) {
  $p = $null
  if (-not $button.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { return $null }
  return ("" + $p.Current.ToggleState) -eq 'On'
}

function Wait-State($button, $want, $ms) {
  for ($i = 0; $i -lt ($ms / 150); $i++) {
    if ((Is-On $button) -eq $want) { return $true }
    Start-Sleep -Milliseconds 150
  }
  return (Is-On $button) -eq $want
}

function Scroll-To($e) {
  $p = $null
  if ($e.TryGetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern, [ref]$p)) {
    $p.ScrollIntoView()
    Start-Sleep -Milliseconds 300
  }
}

# Turns a toggle on or off: Toggle() first, then one checked click on the element after it has
# been scrolled into view (a click from a stale position once turned on the wrong option, 10/27).
function Set-Toggle($w, $button, $want) {
  if ($null -eq (Is-On $button)) { Fail 'not-invokable' 'option has no toggle' }
  if ((Is-On $button) -eq $want) { return 'already' }
  Scroll-To $button
  $p = $null
  $null = $button.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)
  $p.Toggle()
  if (Wait-State $button $want 1000) { return 'toggle' }
  Scroll-To $button
  Click-Element $w $button 'an option'
  if (Wait-State $button $want 1500) { return 'click' }
  Fail 'toggle-failed' 'the option did not change'
}

function Set-On($w, $button) { return Set-Toggle $w $button $true }

# The option buttons of a card (every toggle except "other").
function Card-Options($card, $s) {
  $buttons = Option-Controls $card
  return @($buttons | Where-Object { $_.Current.Name -ne $s.other -and $null -ne (Is-On $_) })
}

# Exactly the chosen options are on (others switched off), or the answer is not sent.
function Make-Exact($w, $card, $s, $labels) {
  $hows = @()
  foreach ($label in $labels) {
    $option = Find-Option $card $label
    if (-not $option) { Fail 'not-found' ('option not on screen; the card has: ' + (Card-Names $card)) }
    try { $hows += Set-Toggle $w $option $true } catch {
      if ("$($_.Exception.Message)" -notmatch '^DESK:(menu-failed|toggle-failed):') { throw }
      # Claude 19.39 sends a single choice as soon as it is picked: the card is gone, so the
      # wait for the option to show as on, and the click after it, found nothing (office 12/22:
      # the answer arrived, the phone was told it failed).
      $names = Card-Names $card
      if (-not $names) { $script:PickSent = $true; return @($hows + 'pick:sent') }
      Fail 'menu-failed' ('an option has no position on screen; the card has: ' + $names)
    }
  }
  foreach ($b in (Card-Options $card $s)) {
    $n = $b.Current.Name
    $chosen = @($labels | Where-Object { $n -eq $_ -or $n.StartsWith("$_ ") }).Count -gt 0
    if (-not $chosen -and (Is-On $b)) { $hows += ('off:' + (Set-Toggle $w $b $false)) }
  }
  foreach ($b in (Card-Options $card $s)) {
    $n = $b.Current.Name
    $chosen = @($labels | Where-Object { $n -eq $_ -or $n.StartsWith("$_ ") }).Count -gt 0
    if ((Is-On $b) -ne $chosen) { Fail 'toggle-failed' 'the options on screen do not match the choice' }
  }
  return $hows
}

# "Other" is a toggle that shows a text box; its toggle state did not follow (live 10/27: a
# Toggle() then a click turned it off again), so the text box appearing is what counts.
function Card-Edit($card) {
  return $card.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Edit)))
}

function Wait-Edit($card, $ms) {
  for ($i = 0; $i -lt ($ms / 200); $i++) {
    if (Card-Edit $card) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return [bool](Card-Edit $card)
}

function Open-Other($w, $card, $s) {
  if (Card-Edit $card) { return 'other:open' }
  $other = Find-Option $card $s.other
  if (-not $other) { Fail 'not-found' 'no other option on the card' }
  Scroll-To $other
  $p = $null
  if ($other.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $p.Toggle() }
  if (Wait-Edit $card 1500) { return 'other:toggle' }
  Scroll-To $other
  Click-Element $w (Find-Option $card $s.other) 'the other option'
  if (Wait-Edit $card 2000) { return 'other:click' }
  Fail 'toggle-failed' 'no text box after choosing other'
}

# True once the question's card (or its button) has left the screen, within $ms.
function Card-Gone($page, $question, $button, $ms) {
  for ($i = 0; $i -lt ($ms / 250); $i++) {
    Start-Sleep -Milliseconds 250
    $card = Find-QuestionCard $page $question
    if (-not $card) { return $true }
    try { if ($button.Current.IsOffscreen -and -not (Find-ByName $card $CT::Button $button.Current.Name)) { return $true } } catch { return $true }
  }
  return $false
}

function Answer-Questions($w, $page, $s, $questions) {
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  $hows = @()
  try {
    Bring-Front $w
    $count = @($questions).Count
    for ($qi = 0; $qi -lt $count; $qi++) {
      $q = @($questions)[$qi]
      # Several questions are shown one page at a time ("next" between them, "submit" last).
      $card = $null
      for ($i = 0; $i -lt 12 -and -not $card; $i++) {
        $card = Find-QuestionCard $page $q.question
        if (-not $card) { Start-Sleep -Milliseconds 250 }
      }
      if (-not $card) { Fail 'question-changed' 'the question is not on screen' }
      $labels = @(@($q.labels) | Where-Object { $_ })
      # "Other" first: in a single-choice question it clears the chosen option itself, which
      # cannot be switched off on its own (live 10/27).
      if ($q.other) { $hows += Open-Other $w $card $s }
      $script:PickSent = $false
      try { $hows += Make-Exact $w $card $s $labels } catch {
        if ("$($_.Exception.Message)" -match '^DESK:' -or (Card-Names $card)) { throw }
        $script:PickSent = $true
      }
      # A single choice sent by its pick (Claude 19.39): the card is gone, nothing to press.
      if ($script:PickSent -or (-not $q.other -and -not (Card-Names $card))) { $hows += 'pick:sent'; continue }
      if ($q.other) {
        $edit = Card-Edit $card
        if (-not $edit) { Fail 'toggle-failed' 'the other text box went away' }
        Paste-Text $w $edit $q.other
      }
      $name = if ($qi -eq $count - 1) { $s.submit } else { $s.next }
      # Claude 19.39 renamed the card's submit button and keeps it outside the question's group
      # (office 12/22: the options were ticked, then "no submit button on the card"; next to
      # skip sat the renamed one): every known name, looked for a few levels up.
      $names = @($name)
      if ($qi -eq $count - 1 -and $s.submit_alt) { $names += @($s.submit_alt) }
      $button = $null
      $around = $card
      $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
      for ($up = 0; $up -le 4 -and -not $button; $up++) {
        if ($up -gt 0) { $around = $walker.GetParent($around) }
        if (-not $around) { break }
        foreach ($n in $names) { if (-not $button) { $button = Find-ByName $around $CT::Button $n } }
      }
      if (-not $button) {
        $buttons = @()
        if ($around) { foreach ($b in $around.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))) { if ($b.Current.Name) { $buttons += $b.Current.Name } } }
        $list = ($buttons -join ' | ')
        Fail 'not-found' ("no '$name' button on the card; buttons around it: " + $list.Substring(0, [Math]::Min(600, $list.Length)))
      }
      Scroll-To $button
      if (-not (Invoke-Element $button)) { Fail 'not-invokable' 'the card button could not be pressed' }
      # Claude 4.4212's card ignores the Invoke (the options toggled, the question stayed; phone
      # 10/31): when the button is still there after a moment, one real click on it.
      if (-not (Card-Gone $page $q.question $button 1500)) {
        Scroll-To $button
        Click-Element $w $button 'the card button'
        $hows += 'submit:click'
        $null = Card-Gone $page $q.question $button 1500
      } else {
        $hows += 'submit:invoke'
      }
    }
    return ($hows -join ',')
  } finally {
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# Codex's question panel above the composer ("question_card" heading, a dismiss button, the title,
# one RadioButton per option or a box for words, skip and send): the container around the title's
# text that holds the send button. (The group's own name is empty when the card has no options.)
# The card is found from its own skip button or heading, never from the question's text: Codex
# also writes the question as a message in the conversation, and climbing from that copy reached
# the whole conversation, whose radio buttons were another card's (office 12/22: "option not on
# screen" for the second of two paged cards).
function Codex-CardBox($scope, $s) {
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $anchors = @()
  if ($s.skip) { $anchors += @($scope.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.AndCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $s.skip)))))) }
  if ($s.question_card) { $anchors += @($scope.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.AndCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $s.question_card)))))) }
  foreach ($a in $anchors) {
    $box = $a
    for ($i = 0; $i -lt 8; $i++) {
      $box = $walker.GetParent($box)
      if (-not $box) { break }
      # Several cards waiting are paged ("1 of 2", home PC 11/19): each but the last has
      # submit_next instead of the send button.
      $send = (Find-ByName $box $CT::Button $s.submit)
      if (-not $send -and $s.submit_next) { $send = Find-ByName $box $CT::Button $s.submit_next }
      if (-not $send) { continue }
      if ($s.question_card -and -not (Find-ByName $box $CT::Text $s.question_card)) { continue }
      return $box
    }
  }
  return $null
}

# The card, when the page it shows asks this question.
function Find-CodexCard($scope, $s, $question) {
  $prefix = ($question -replace '\s', '')
  $prefix = $prefix.Substring(0, [Math]::Min(15, $prefix.Length))
  $box = Codex-CardBox $scope $s
  if (-not $box) { return $null }
  $texts = $box.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text)))
  foreach ($t in $texts) {
    if (($t.Current.Name -replace '\s', '').StartsWith($prefix)) { return $box }
  }
  return $null
}

# Whether the card has other pages (its previous or next question button can be pressed).
function Codex-CardPaged($box, $s) {
  foreach ($name in @($s.question_prev, $s.question_next)) {
    if (-not $name) { continue }
    $b = Find-ByName $box $CT::Button $name
    if ($b -and $b.Current.IsEnabled) { return $true }
  }
  return $false
}

# The card turned to the page asking this question: the previous pages first, then the next
# ones. Only turns pages; answers nothing.
function Find-CodexCardPaged($scope, $s, $question) {
  $card = Find-CodexCard $scope $s $question
  if ($card) { return $card }
  foreach ($name in @($s.question_prev, $s.question_next)) {
    if (-not $name) { continue }
    for ($i = 0; $i -lt 8; $i++) {
      $box = Codex-CardBox $scope $s
      if (-not $box) { return $null }
      $b = Find-ByName $box $CT::Button $name
      if (-not $b -or -not $b.Current.IsEnabled) { break }
      if (-not (Invoke-Element $b)) { break }
      Start-Sleep -Milliseconds 300
      $card = Find-CodexCard $scope $s $question
      if ($card) { return $card }
    }
  }
  return $null
}

function Codex-Option($card, $label) {
  $radios = $card.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::RadioButton)))
  foreach ($r in $radios) {
    $n = $r.Current.Name
    if ($n -eq $label -or $n.StartsWith("$label ")) { return $r }
  }
  return $null
}

function Codex-Card-Gone($scope, $s, $question, $ms) {
  for ($i = 0; $i -lt ($ms / 250); $i++) {
    Start-Sleep -Milliseconds 250
    if (-not (Find-CodexCard $scope $s $question)) { return $true }
  }
  return -not (Find-CodexCard $scope $s $question)
}

# Codex: picking an option sends the answer by itself (live 11/5); words go into the card's box and
# then its send button. Questions come one card at a time.
function Answer-CodexQuestions($w, $page, $s, $questions) {
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  $hows = @()
  try {
    # Picking an option needs no foreground (a UI Automation pattern does it), so a window that
    # cannot be brought up does not stop it: an administrator's hidden console held the foreground
    # after the elevated companion restarted, and Windows lets no ordinary program take it from
    # there (home PC 11/19 06:52, "in front: powershell"). Words still need the window in front.
    $fronted = $true
    try { Bring-Front $w } catch {
      $words = @(@($questions) | Where-Object { -not @(@($_.labels) | Where-Object { $_ }).Count })
      if ($words.Count -or "$_" -notmatch '^DESK:focus-failed:') { throw }
      $fronted = $false
      $hows += 'behind'
    }
    foreach ($q in @($questions)) {
      $card = $null
      for ($i = 0; $i -lt 12 -and -not $card; $i++) {
        $card = Find-CodexCard $page $s $q.question
        if (-not $card) { $card = Find-CodexCard $w $s $q.question }
        if (-not $card) { Start-Sleep -Milliseconds 250 }
      }
      if (-not $card) { $card = Find-CodexCardPaged $page $s $q.question }
      if (-not $card) { Fail 'question-changed' 'the question is not on screen' }
      $labels = @(@($q.labels) | Where-Object { $_ })
      if ($labels.Count -gt 1) { Fail 'not-supported' 'one option per question' }
      if ($labels.Count -eq 1) {
        $option = Codex-Option $card $labels[0]
        if (-not $option) { Fail 'not-found' 'option not on screen' }
        Scroll-To $option
        $p = $null
        if ($option.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $p.Select(); $hows += 'select' }
        elseif (Invoke-Element $option) { $hows += 'invoke' }
        elseif ($fronted) { Click-Element $w $option 'the option'; $hows += 'click' }
        else { Fail 'focus-failed' 'the option has no pattern and the window cannot come to the front' }
        if (-not (Codex-Card-Gone $page $s $q.question 2000)) {
          if (-not $fronted) { Fail 'toggle-failed' 'the card stayed after the pick (the window could not come to the front for a click)' }
          # The pattern may be taken without the page reacting: one real click on it.
          $card = Find-CodexCard $page $s $q.question
          $option = if ($card) { Codex-Option $card $labels[0] } else { $null }
          if ($option) { Scroll-To $option; Click-Element $w $option 'the option'; $hows += 'click' }
          if (-not (Codex-Card-Gone $page $s $q.question 2000)) { Fail 'toggle-failed' 'the card stayed after the pick' }
        }
      } else {
        $edit = Card-Edit $card
        if (-not $edit) { Fail 'not-found' 'no text box on the card' }
        Scroll-To $edit
        Paste-Text $w $edit $q.other
        $send = Find-ByName $card $CT::Button $s.submit
        if (-not $send -and $s.submit_next) { $send = Find-ByName $card $CT::Button $s.submit_next }
        if (-not $send) { Fail 'not-found' "no '$($s.submit)' button on the card" }
        if (-not (Invoke-Element $send)) { Click-Element $w $send 'the send button' }
        $hows += 'words:send'
        if (-not (Codex-Card-Gone $page $s $q.question 2500)) { Fail 'toggle-failed' 'the card stayed after sending' }
      }
    }
    return ($hows -join ',')
  } finally {
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# Pastes into a text box without pressing Enter (the "other" answer), keeping the clipboard.
function Paste-Text($w, $edit, $text) {
  $saved = Save-Clipboard
  if ($saved['__unsafe']) { Fail 'clipboard-unsafe' 'the clipboard holds data that cannot be restored' }
  try {
    $edit.SetFocus()
    Start-Sleep -Milliseconds 250
    if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) { Fail 'focus-failed' 'focus moved' }
    Set-PrivateText $text
    [System.Windows.Forms.SendKeys]::SendWait('^v')
    Start-Sleep -Milliseconds 400
  } finally {
    Restore-Clipboard $saved
  }
}

# The first button in $scope whose name starts with $prefix (the composer's model and usage
# buttons); $null without a prefix or a match.
function Prefixed-Button($scope, $prefix) {
  if (-not $prefix) { return $null }
  $buttons = $scope.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))
  foreach ($b in $buttons) { if ($b.Current.Name.StartsWith($prefix)) { return $b } }
  return $null
}

# The model button names the model, then the effort: "<model_strip>Opus 5.5 <effort>" (Claude
# starts with a label to strip, Codex with the model itself).
function Shows-Model($button, $s, $label) {
  $rest = $button.Current.Name
  if ($s.model_strip -and $rest.StartsWith($s.model_strip)) { $rest = $rest.Substring($s.model_strip.Length) }
  $rest = $rest.Trim()
  return ($rest -eq $label -or $rest.StartsWith("$label "))
}

function Wait-Named($w, $type, $name, $tries) {
  for ($i = 0; $i -lt $tries; $i++) {
    $hit = Find-InApp $w $type $name
    if ($hit) { return $hit }
    Start-Sleep -Milliseconds 250
  }
  return $null
}

# Collapses $name if it is expanded (Codex leaves its menus open after a pick).
function Collapse-Named($w, $name) {
  if (-not $name) { return }
  $e = Find-InApp $w $CT::Button $name
  $p = $null
  if ($e -and $e.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p) -and ("" + $p.Current.ExpandCollapseState) -eq 'Expanded') {
    $p.Collapse()
  }
}

# Codex's model button, named "GPT-...". While its menu is left open the button is named after
# the menu (effort_menu) instead (home PC 11/22: after one pick from the phone the menu stayed
# open behind Claude, and every later pick failed with "no model button"): close that menu (its
# Collapse, else Escape with Codex in front) and look again.
function Codex-ModelButton($w, $page, $s) {
  $button = Prefixed-Button $page $s.model_prefix
  if (-not $button) { $button = Prefixed-Button $w $s.model_prefix }
  if ($button -or -not $s.effort_menu) { return $button }
  $open = Find-InApp $w $CT::Button $s.effort_menu
  if (-not $open) { return $null }
  $p = $null
  if ($open.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { try { $p.Collapse() } catch { } }
  for ($i = 0; $i -lt 8 -and -not $button; $i++) { Start-Sleep -Milliseconds 250; $button = Prefixed-Button $w $s.model_prefix }
  if ($button) { return $button }
  Bring-Front $w
  for ($k = 0; $k -lt 3 -and -not $button; $k++) {
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    for ($i = 0; $i -lt 4 -and -not $button; $i++) { Start-Sleep -Milliseconds 250; $button = Prefixed-Button $w $s.model_prefix }
  }
  return $button
}

# Codex: UI Automation only, no mouse or keys, works with the window minimized (read live 10/27):
# Expand the model button, Invoke "select model", Invoke the model's radio button, then the
# button must name it; menus left open are collapsed by their own buttons.
function Set-CodexModel($w, $page, $s, $label) {
  $button = Codex-ModelButton $w $page $s
  if (-not $button) { Fail 'not-found' 'no model button on screen' }
  if (Shows-Model $button $s $label) { return 'already' }
  $p = $null
  if (-not $button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { Fail 'not-invokable' 'the model button does not expand' }
  # Codex 26.1111 (home PC 11/15) opens the menu only while its window is in front (a full-screen
  # Moonlight in front: "the model menu did not open"), and after the pick it goes back to the
  # top menu, open, its button then named after the menu (effort_menu) instead of the model: the
  # pick had worked but was reported as failed. So: up front, then close the menu and look.
  try {
    Bring-Front $w
    $item = Open-PatternMenu $w $p $CT::MenuItem $s.model_menu_item 20
    if (-not $item) { Fail 'model-failed' 'the model menu did not open' }
    if (-not (Invoke-Element $item)) { Fail 'not-invokable' 'the model item could not be pressed' }
    $radio = Wait-Named $w $CT::RadioButton $label 20
    if (-not $radio) { Fail 'model-failed' ("the model is not in the menu; radio buttons: " + ((Radio-Names $w) -join ' | ')) }
    if (-not (Invoke-Element $radio)) { Fail 'not-invokable' 'the model could not be chosen' }
    for ($i = 0; $i -lt 20; $i++) {
      Start-Sleep -Milliseconds 250
      $now = Prefixed-Button $w $s.model_prefix
      if ($now -and (Shows-Model $now $s $label)) { return 'invoke' }
      if ($i -ge 2) { Collapse-Named $w $s.effort_menu }
      if ($i -eq 6) { Close-Claude-Menus $w }
    }
    Fail 'model-failed' 'the model button does not show the chosen model'
  } finally {
    Start-Sleep -Milliseconds 300
    Collapse-Named $w $s.effort_menu
    $again = Prefixed-Button $w $s.model_prefix
    if ($again) { $q = $null; if ($again.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$q) -and ("" + $q.Current.ExpandCollapseState) -eq 'Expanded') { $q.Collapse() } }
  }
}

# Codex's reasoning effort is a slider in the model button's menu (the "performance" item: a
# tick rail with one tick per effort and no element per tick; read live 11/8 on Codex 26.1027,
# where the model button then names the effort after the model). The arrow keys were unreliable
# (10/27), so the tick is clicked by position: the ticks sit evenly between half the rail's
# height from each end. The menu's status line ("item 2 of 4", effort_status) confirms the pick.
function Set-CodexEffort($w, $page, $s, $label) {
  $button = Codex-ModelButton $w $page $s
  if (-not $button) { Fail 'not-found' 'no model button on screen' }
  if (Shows-Effort $button $label) { return 'already' }
  $k = [array]::IndexOf(@($s.efforts), $label)
  if ($k -lt 0) { Fail 'bad-request' 'unknown effort' }
  $n = @($s.efforts).Count
  $p = $null
  if (-not $button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { Fail 'not-invokable' 'the model button does not expand' }
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  try {
    Bring-Front $w
    $menu = Open-PatternMenu $w $p $CT::Menu $s.effort_menu 12
    if (-not $menu) { Fail 'model-failed' 'the model menu did not open' }
    # The slider item is in the control view; its tick rail only in the raw view (11/8).
    $item = $null
    for ($i = 0; $i -lt 12 -and -not $item; $i++) {
      $item = Find-ByName $menu $CT::MenuItem $s.effort_slider
      if (-not $item) { Start-Sleep -Milliseconds 250 }
    }
    if (-not $item) { Fail 'model-failed' 'the effort slider is not in the menu' }
    # The status line names the tick (effort_status); the button names the effort once closed.
    $want = [string]::Format($s.effort_status, $k + 1)
    # Codex 26.1111 (home PC 11/15) moves its slider with the arrow keys ("use the left and right
    # arrow keys", it says) and no longer with a click on the rail: focus the item, all the way
    # left, then right to the tick. The click by position stays for when the keys do nothing.
    $seen = ''
    try { $item.SetFocus() } catch { }
    Start-Sleep -Milliseconds 300
    if ([DeskWin]::GetForegroundWindow() -eq [IntPtr]$w.Current.NativeWindowHandle) {
      for ($i = 0; $i -lt $n; $i++) { [System.Windows.Forms.SendKeys]::SendWait('{LEFT}'); Start-Sleep -Milliseconds 150 }
      for ($i = 0; $i -lt $k; $i++) { [System.Windows.Forms.SendKeys]::SendWait('{RIGHT}'); Start-Sleep -Milliseconds 250 }
      $seen = Effort-Status $menu $s 8 $want
    }
    if (-not $seen.Contains($want)) {
      $rail = Find-RawClass $item $s.effort_rail 6
      if (-not $rail) { $rail = $item }
      $r = $rail.Current.BoundingRectangle
      if ($r.IsEmpty -or $r.Width -lt 2) { Fail 'model-failed' 'the effort slider has no position on screen' }
      $pad = $r.Height / 2
      $x = $r.X + $pad + $k * ($r.Width - 2 * $pad) / ($n - 1)
      Click-Point $w $x ($r.Y + $r.Height / 2) 'the effort slider'
      $seen = Effort-Status $menu $s 12 $want
    }
    if (-not $seen.Contains($want)) { Fail 'model-failed' ("the slider did not land on the effort; status: " + $seen) }
    # The pick is made; the button names it once the menu has closed (the collapse alone left
    # the menu open on 11/8, so Esc follows it). A slow button is not a failed pick.
    Collapse-Named $w $s.effort_menu
    Close-Claude-Menus $w
    for ($i = 0; $i -lt 20; $i++) {
      Start-Sleep -Milliseconds 250
      $now = Prefixed-Button $w $s.model_prefix
      if ($now -and (Shows-Effort $now $label)) { return 'click' }
    }
    return 'status'
  } finally {
    Start-Sleep -Milliseconds 300
    Collapse-Named $w $s.effort_menu
    $again = Prefixed-Button $w $s.model_prefix
    if ($again) { $q = $null; if ($again.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$q) -and ("" + $q.Current.ExpandCollapseState) -eq 'Expanded') { try { $q.Collapse() } catch { } } }
    # The menu stayed open after the collapse once (11/8): Esc while Codex is still in front.
    Close-Claude-Menus $w
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# The effort menu's status line ("<model> <tick>, item 2 of 5"), once it names $want or after
# $tries looks a quarter second apart.
function Effort-Status($menu, $s, $tries, $want) {
  $seen = ''
  for ($i = 0; $i -lt $tries; $i++) {
    Start-Sleep -Milliseconds 250
    $seen = ''
    foreach ($t in $menu.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text)))) {
      $name = "$($t.Current.Name)"
      if ($name.Contains($s.effort_status_mark)) { $seen = $name; break }
    }
    if ($seen.Contains($want)) { break }
  }
  return $seen
}

# The first element under $root (raw view, so parts the control view hides) whose class name
# contains $part, at most $depth levels down.
function Find-RawClass($root, $part, $depth) {
  $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker
  $child = $raw.GetFirstChild($root)
  while ($child) {
    if ("$($child.Current.ClassName)" -like "*$part*") { return $child }
    if ($depth -gt 0) {
      $hit = Find-RawClass $child $part ($depth - 1)
      if ($hit) { return $hit }
    }
    $child = $raw.GetNextSibling($child)
  }
  return $null
}

# The app's own update button: Claude's starts with update_prefix and names the version
# ("restart to update v4.29.0"); Codex's is exactly update_prefix (update_exact), or since its
# sidebar layout one of update_notify ("update available", bottom left, home PC 11/01).
function Is-UpdateButton($s, $n) {
  if (-not $n) { return $false }
  if ($s.update_notify -and (@($s.update_notify) -contains $n)) { return $true }
  if (-not $s.update_prefix) { return $false }
  if ($s.update_exact) { return $n -eq $s.update_prefix }
  return $n.StartsWith($s.update_prefix)
}

# Codex's fast mode (the lightning toggle in the model menu, read from the app's own strings
# 10/29): the menu shows "enable fast mode" while it is off and "enable standard mode" while it
# is on, so the label that is there tells the state and pressing it switches. Of any control type.
function Set-CodexFast($w, $page, $s, $on) {
  if (-not $s.fast_on -or -not $s.fast_off) { Fail 'not-supported' 'no fast mode labels' }
  $button = Prefixed-Button $page $s.model_prefix
  if (-not $button) { $button = Prefixed-Button $w $s.model_prefix }
  if (-not $button) { Fail 'not-found' 'no model button on screen' }
  $p = $null
  if (-not $button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { Fail 'not-invokable' 'the model button does not expand' }
  $want = if ($on) { $s.fast_off } else { $s.fast_on }
  $press = if ($on) { $s.fast_on } else { $s.fast_off }
  try {
    $p.Expand()
    $hit = $null
    for ($i = 0; $i -lt 12 -and -not $hit; $i++) {
      Start-Sleep -Milliseconds 250
      if (Find-AnyInApp $w $want) { return 'already' }
      $hit = Find-AnyInApp $w $press
    }
    if (-not $hit) { Fail 'fast-failed' ("no fast mode switch in the model menu; buttons: " + ((Button-Names $w) -join ' | ')) }
    if (-not (Invoke-Element $hit)) {
      $t = $null
      if ($hit.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$t)) { $t.Toggle() }
      else { Fail 'not-invokable' 'the fast mode switch could not be pressed' }
    }
    for ($i = 0; $i -lt 12; $i++) {
      Start-Sleep -Milliseconds 250
      if (Find-AnyInApp $w $want) { return 'invoke' }
    }
    # Some menus close on a pick: open it again to read the switch.
    if (-not (Find-AnyInApp $w $press)) {
      $p.Expand()
      for ($i = 0; $i -lt 8; $i++) {
        Start-Sleep -Milliseconds 250
        if (Find-AnyInApp $w $want) { return 'invoke' }
      }
    }
    Fail 'fast-failed' 'the switch does not show the new state'
  } finally {
    Start-Sleep -Milliseconds 300
    $again = Prefixed-Button $w $s.model_prefix
    if ($again) { $q = $null; if ($again.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$q) -and ("" + $q.Current.ExpandCollapseState) -eq 'Expanded') { $q.Collapse() } }
  }
}

function Button-Names($w) {
  return @($w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button))) |
    ForEach-Object { $_.Current.Name } | Where-Object { $_ } | Select-Object -First 40)
}

# An element of any type named $name in the app's windows.
function Find-AnyInApp($w, $name) {
  $cond = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)
  $hit = $w.FindFirst($Tree::Descendants, $cond)
  if ($hit) { return $hit }
  foreach ($other in $AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($other.Current.ProcessId -eq $w.Current.ProcessId -and -not (Same-Element $other $w)) {
      $hit = $other.FindFirst($Tree::Descendants, $cond)
      if ($hit) { return $hit }
    }
  }
  return $null
}

# Elements named $name in the app's window or in its other top-level windows (menus may open in
# a popup window of their own).
function Find-InApp($w, $type, $name) {
  $hit = Find-ByName $w $type $name
  if ($hit) { return $hit }
  foreach ($other in $AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($other.Current.ProcessId -eq $w.Current.ProcessId -and -not (Same-Element $other $w)) {
      $hit = Find-ByName $other $type $name
      if ($hit) { return $hit }
    }
  }
  return $null
}

function Radio-Names($w) {
  return @($w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::RadioButton))) |
    ForEach-Object { $_.Current.Name })
}

# The model's radio button: named exactly $label, or "$label <tag>" (Claude 11/17 on one PC
# lists "Opus 5.5" with a tag after it).
function Find-ModelRadio($w, $label) {
  $hit = Find-InApp $w $CT::RadioButton $label
  if ($hit) { return $hit }
  $cond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::RadioButton)
  $roots = @($w)
  foreach ($other in $AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($other.Current.ProcessId -eq $w.Current.ProcessId -and -not (Same-Element $other $w)) { $roots += $other }
  }
  foreach ($root in $roots) {
    foreach ($r in $root.FindAll($Tree::Descendants, $cond)) {
      if ($r.Current.Name.StartsWith("$label ")) { return $r }
    }
  }
  return $null
}

# Picks $label in the model menu of the conversation $page: one checked click opens the menu
# (read live 10/27: models are radio buttons there), the radio is selected (Select, else one
# checked click), and only a model button that then names $label counts.
function Set-Model($w, $page, $s, $label) {
  $button = Prefixed-Button $page $s.model_prefix
  if (-not $button) { $button = Prefixed-Button $w $s.model_prefix }
  if (-not $button) { Fail 'not-found' 'no model button on screen' }
  if (Shows-Model $button $s $label) { return 'already' }
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  try {
    Bring-Front $w
    Click-Element $w $button 'the model button'
    $radio = $null
    for ($i = 0; $i -lt 12 -and -not $radio; $i++) {
      Start-Sleep -Milliseconds 250
      $radio = Find-ModelRadio $w $label
    }
    if (-not $radio) {
      $seen = (Radio-Names $w) -join ' | '
      [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
      Fail 'model-failed' ("the model is not in the menu; radio buttons: " + $seen)
    }
    $how = 'select'
    $p = $null
    if ($radio.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $p.Select() }
    else { $how = 'none' }
    for ($i = 0; $i -lt 6; $i++) {
      Start-Sleep -Milliseconds 250
      $now = Prefixed-Button $w $s.model_prefix
      if ($now -and (Shows-Model $now $s $label)) { return $how }
    }
    $radio = Find-ModelRadio $w $label
    if ($radio) {
      Click-Element $w $radio 'the model choice'
      $how = 'click'
      for ($i = 0; $i -lt 12; $i++) {
        Start-Sleep -Milliseconds 250
        $now = Prefixed-Button $w $s.model_prefix
        if ($now -and (Shows-Model $now $s $label)) { return $how }
      }
    }
    if (Find-ModelRadio $w $label) { [System.Windows.Forms.SendKeys]::SendWait('{ESC}') }
    Fail 'model-failed' 'the model button does not show the chosen model'
  } finally {
    # A menu left open would swallow the next keystrokes.
    Start-Sleep -Milliseconds 200
    if (Find-ModelRadio $w $label) { [System.Windows.Forms.SendKeys]::SendWait('{ESC}') }
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# Rests the cursor on the centre of $e (no click), only when $w or a popup of the same app is
# the top window there: Claude's effort submenu opens on hover only (read live 10/27).
function Hover-Element($w, $e, $what) {
  $r = $e.Current.BoundingRectangle
  if ($r.IsEmpty -or $r.Width -lt 2) { Fail 'menu-failed' "$what has no position on screen" }
  $pt = New-Object DeskWin+POINT
  $pt.X = [int]($r.X + $r.Width / 2); $pt.Y = [int]($r.Y + $r.Height / 2)
  $top = [DeskWin]::GetAncestor([DeskWin]::WindowFromPoint($pt), 2)
  $owner = [uint32]0
  $null = [DeskWin]::GetWindowThreadProcessId($top, [ref]$owner)
  if ($owner -ne [uint32]$w.Current.ProcessId) { Fail 'focus-failed' "another window covers $what" }
  [DeskWin]::SetCursorPos($pt.X, $pt.Y) | Out-Null
}

# The radio button (or menu item) named "<label>" or "<label> <description>" in the app's windows.
function Find-Labelled($w, $type, $label) {
  foreach ($win in $AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($win.Current.ProcessId -ne $w.Current.ProcessId) { continue }
    foreach ($e in $win.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $type)))) {
      $n = $e.Current.Name
      if ($n -eq $label -or $n.StartsWith("$label ")) { return $e }
    }
  }
  return $null
}

function Wait-Labelled($w, $type, $label, $tries) {
  for ($i = 0; $i -lt $tries; $i++) {
    $hit = Find-Labelled $w $type $label
    if ($hit) { return $hit }
    Start-Sleep -Milliseconds 250
  }
  return $null
}

# Opens a menu button: its ExpandCollapse pattern first, else one checked click.
function Open-Menu($w, $button, $what) {
  $p = $null
  if ($button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { $p.Expand(); return }
  Click-Element $w $button $what
}

# Esc closes Claude's menus; only while Claude is the foreground window.
function Close-Claude-Menus($w) {
  for ($i = 0; $i -lt 2; $i++) {
    $open = $w.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Menu)))
    if (-not $open) { return }
    if ([DeskWin]::GetForegroundWindow() -ne [IntPtr]$w.Current.NativeWindowHandle) { return }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Start-Sleep -Milliseconds 300
  }
}

# The model button ends with the effort: "<prefix>Opus 5.5 <effort>".
function Shows-Effort($button, $label) { return $button.Current.Name.EndsWith(" $label") }

# Claude's effort: model menu -> rest the cursor on the effort item -> its radio button.
function Set-Effort($w, $page, $s, $label) {
  $button = Prefixed-Button $page $s.model_prefix
  if (-not $button) { $button = Prefixed-Button $w $s.model_prefix }
  if (-not $button) { Fail 'not-found' 'no model button on screen' }
  if (Shows-Effort $button $label) { return 'already' }
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  try {
    Bring-Front $w
    Open-Menu $w $button 'the model button'
    $item = Wait-Labelled $w $CT::MenuItem $s.effort_item 12
    if (-not $item) { Fail 'model-failed' 'the effort item is not in the model menu' }
    Hover-Element $w $item 'the effort item'
    $radio = Wait-Labelled $w $CT::RadioButton $label 12
    if (-not $radio) { Fail 'model-failed' ("the effort is not in the menu; radio buttons: " + ((Radio-Names $w) -join ' | ')) }
    if (-not (Invoke-Element $radio)) { Fail 'not-invokable' 'the effort could not be chosen' }
    for ($i = 0; $i -lt 12; $i++) {
      Start-Sleep -Milliseconds 250
      $now = Prefixed-Button $w $s.model_prefix
      if ($now -and (Shows-Effort $now $label)) { return 'invoke' }
    }
    Fail 'model-failed' 'the model button does not show the chosen effort'
  } finally {
    Start-Sleep -Milliseconds 200
    Close-Claude-Menus $w
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# The names a mode goes by on screen: the phone's label and its newer spellings (mode_aliases,
# e.g. Claude 11/22 renamed one mode in the menu).
function Mode-Spellings($s, $label) {
  $names = @($label)
  if ($s.mode_aliases -and $s.mode_aliases.$label) { $names += @($s.mode_aliases.$label) }
  return $names
}

# Claude's permission mode button is named after the current mode, which can also be one the
# menu does not offer (mode_extra_buttons: home PC 11/22 showed one set outside the menu).
function Mode-Button($scope, $s) {
  $known = @($s.modes) + @($s.mode_extra_buttons)
  foreach ($m in @($s.modes)) { $known += @(Mode-Spellings $s $m) }
  $buttons = $scope.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))
  foreach ($b in $buttons) { if ($known -contains (Mode-Name $s $b.Current.Name)) { return $b } }
  return $null
}

# The mode a mode button shows: on a new conversation's page it reads "<mode_prefix><mode>"
# (office 11/23, the repair's new conversation failed on it), in a conversation just "<mode>".
function Mode-Name($s, $name) {
  if ($s.mode_prefix -and $name -and $name.StartsWith($s.mode_prefix)) { return $name.Substring($s.mode_prefix.Length) }
  return $name
}

function Set-ClaudeMode($w, $page, $s, $label) {
  $want = @(Mode-Spellings $s $label)
  $button = Mode-Button $page $s
  if (-not $button) { $button = Mode-Button $w $s }
  if (-not $button) { Fail 'not-found' 'no permission mode button on screen' }
  if ($want -contains (Mode-Name $s $button.Current.Name)) { return 'already' }
  $before = [DeskWin]::GetForegroundWindow()
  $cursor = New-Object DeskWin+POINT
  [DeskWin]::GetCursorPos([ref]$cursor) | Out-Null
  try {
    Bring-Front $w
    Open-Menu $w $button 'the permission mode button'
    $radio = $null
    for ($i = 0; $i -lt 12 -and -not $radio; $i++) {
      foreach ($name in $want) { if (-not $radio) { $radio = Find-Labelled $w $CT::RadioButton $name } }
      if (-not $radio) { Start-Sleep -Milliseconds 250 }
    }
    if (-not $radio) { Fail 'model-failed' ("the mode is not in the menu; radio buttons: " + ((Radio-Names $w) -join ' | ')) }
    if (-not (Invoke-Element $radio)) { Fail 'not-invokable' 'the mode could not be chosen' }
    for ($i = 0; $i -lt 12; $i++) {
      Start-Sleep -Milliseconds 250
      $now = Mode-Button $w $s
      if ($now -and ($want -contains (Mode-Name $s $now.Current.Name))) { return 'invoke' }
    }
    Fail 'model-failed' 'the permission mode button does not show the chosen mode'
  } finally {
    Start-Sleep -Milliseconds 200
    Close-Claude-Menus $w
    [DeskWin]::SetCursorPos($cursor.X, $cursor.Y) | Out-Null
    Restore-Front $before
  }
}

# Codex: UI Automation only. Its permission button does not show the current mode, so a pick
# can only be checked by the next turn; 'invoke' means the menu item was pressed.
function Set-CodexMode($w, $page, $s, $label) {
  $button = Find-ByName $page $CT::Button $s.permission_button
  if (-not $button) { $button = Find-ByName $w $CT::Button $s.permission_button }
  if (-not $button) { Fail 'not-found' 'no permission button on screen' }
  $p = $null
  if (-not $button.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { Fail 'not-invokable' 'the permission button does not expand' }
  $p.Expand()
  $item = Wait-Labelled $w $CT::MenuItem $label 16
  if (-not $item) { Fail 'model-failed' 'the mode is not in the permission menu' }
  if (-not (Invoke-Element $item)) { Fail 'not-invokable' 'the mode could not be chosen' }
  Start-Sleep -Milliseconds 600
  return 'invoke'
}

# The stop button Claude shows while a turn runs, inside the conversation's page.
function Stop-Turn($w, $page, $s) {
  if (-not $s.stop) { Fail 'not-supported' 'no stop button name for this app' }
  $b = Find-ByName $page $CT::Button $s.stop
  if (-not $b) { $b = Find-ByName $w $CT::Button $s.stop }
  if (-not $b) { Fail 'not-running' 'no stop button: nothing is running' }
  if (-not (Invoke-Element $b)) { Fail 'not-invokable' 'the stop button could not be pressed' }
  return 'invoke'
}

# The usage button expands to a card (Claude 4.x, read 10/28): the group named usage_card holds,
# per limit, a Text label, a Text with its reset time and a ProgressBar named like the label whose
# value is the percent. Expanding works through UI Automation alone, also on a window in the
# tray. A card someone opened stays open; one opened here is closed again.
function Read-UsageCard($w, $s) {
  $btn = $null
  foreach ($b in $w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))) {
    $n = $b.Current.Name
    if ($n -and $n.StartsWith($s.usage_prefix)) { $btn = $b; break }
  }
  if (-not $btn) { Fail 'not-found' 'usage button not found' }
  try { $ec = $btn.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern) } catch { Fail 'not-invokable' 'the usage button does not expand' }
  $opened = $false
  if ($ec.Current.ExpandCollapseState -ne [System.Windows.Automation.ExpandCollapseState]::Expanded) { $ec.Expand(); $opened = $true }
  try {
    $group = $null
    for ($i = 0; $i -lt 12 -and -not $group; $i++) {
      $group = Find-ByName $w $CT::Group $s.usage_card
      if (-not $group) { Start-Sleep -Milliseconds 250 }
    }
    if (-not $group) { Fail 'not-found' 'the usage card did not show' }
    $rows = @(); $texts = @()
    foreach ($e in $group.FindAll($Tree::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $type = $e.Current.ControlType
      if ($type -eq $CT::Text) { $texts += $e.Current.Name }
      elseif ($type -eq $CT::ProgressBar) {
        $value = $null
        try { $value = $e.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value } catch { }
        $label = $e.Current.Name
        $reset = @($texts | Where-Object { $_ -and $_ -ne $label }) | Select-Object -Last 1
        $rows += ,@{ label = $label; percent = $value; reset = $reset }
        $texts = @()
      }
    }
    return @{ rows = $rows; how = $(if ($opened) { 'expanded' } else { 'open' }) }
  } finally {
    if ($opened) { try { $ec.Collapse() } catch { } }
  }
}

# Windows that pop up and wait for an answer (a firewall question, a message box) and keep the
# desktop apps from coming to the front: shown, cannot be minimized (or a standard dialog), and
# have buttons. Main windows, the shell's own pop-ups and notifications are not listed.
$PageDialogApps = @('claude', 'ChatGPT')
$PopupSkip = @('ShellExperienceHost', 'StartMenuExperienceHost', 'SearchHost', 'TextInputHost', 'LockApp', 'cua-driver')
# Claude for Chrome (the browser extension) asks in a window of its own before reading a site
# ("New permissions required ... Allow this action / Decline", seen 10/31 while Claude Code
# browsed); only windows with that title are searched, not every Chrome window.
$ExtensionTitle = 'Claude for Chrome'
# The elevated companion's own approval window on the PC (desk_remote_elevated.ps1 -Ask).
$CompanionTitle = 'DeskRemote'
$ExtensionAllow = 'Allow this action'
$ExtensionDecline = 'Decline'

function Popup-Buttons($win) {
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $out = @()
  foreach ($b in $win.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))) {
    $name = "$($b.Current.Name)".Trim()
    if (-not $name -or -not $b.Current.IsEnabled -or $b.Current.IsOffscreen) { continue }
    $parent = $walker.GetParent($b)
    if ($parent -and $parent.Current.ControlType -eq $CT::TitleBar) { continue }  # minimize, close
    $out += $b
  }
  return $out
}

# Every enabled, named button, drawn on screen or not: a Chrome window covered by another one
# reports its buttons as off screen (the extension's card went unseen that way, 10/31).
function Any-Buttons($win) {
  $out = @()
  foreach ($b in $win.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))) {
    $name = "$($b.Current.Name)".Trim()
    if ($name -and $b.Current.IsEnabled) { $out += $b }
  }
  return $out
}

function Dialog-Buttons($hwnd) {
  return @([DeskWin]::Children($hwnd, 'Button') | Where-Object { [DeskWin]::IsWindowEnabled($_) -and [DeskWin]::Text($_) })
}

function Find-Popups($c) {
  $found = @()
  $windows = @($AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition))
  $listed = @{}
  foreach ($w in $windows) { try { $listed[[int64]$w.Current.NativeWindowHandle] = $true } catch { } }
  foreach ($h in [DeskWin]::VisibleDialogs()) {
    if (-not $listed[[int64]$h]) { try { $windows += $AE::FromHandle($h) } catch { } }
  }
  foreach ($w in $windows) {
    try {
      $cur = $w.Current
      if ($cur.IsOffscreen) { continue }
      $dialog = $cur.ClassName -eq '#32770'
      $pattern = $null
      $hasPattern = $w.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$pattern)
      if (-not $hasPattern -and -not $dialog) { continue }
      $proc = 'unknown'
      try { $proc = (Get-Process -Id $cur.ProcessId -ErrorAction Stop).ProcessName } catch { }
      if ($PopupSkip -contains $proc) { continue }
      if ($proc -eq 'explorer' -and -not $dialog) { continue }
      if ("$($cur.Name)".StartsWith($CompanionTitle)) { continue }  # the companion asks on the PC itself
      $elevated = $false
      try { $elevated = [DeskWin]::IsElevated([uint32]$cur.ProcessId) } catch { }
      # An installer's wizard page can be minimized but not maximized (the MSI folder page, 11/5):
      # an administrator's window like that is a question too, not a main window.
      $wizard = $elevated -and $hasPattern -and -not $pattern.Current.CanMaximize
      if ($hasPattern -and $pattern.Current.CanMinimize -and -not $dialog -and -not $wizard) { continue }
      $hwnd = [IntPtr]$cur.NativeWindowHandle
      $buttons = @(Popup-Buttons $w | ForEach-Object { $_.Current.Name.Trim() } | Select-Object -Unique)
      $texts = @($w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text))) |
        ForEach-Object { "$($_.Current.Name)".Trim() } | Where-Object { $_ } | Select-Object -Unique)
      # An administrator's window shows this user only panes (UIPI): its buttons and words are read
      # as Win32 child windows, like a standard dialog's (an MSI wizard page, 11/5).
      if (-not $buttons -and ($dialog -or $elevated)) {
        $buttons = @(Dialog-Buttons $hwnd | ForEach-Object { [DeskWin]::Text($_) } | Select-Object -Unique)
        $texts = @([DeskWin]::Children($hwnd, 'Static') | Where-Object { [DeskWin]::IsWindowEnabled($_) } |
          ForEach-Object { [DeskWin]::Text($_) } | Where-Object { $_ })
      }
      if (-not $buttons) { continue }
      $text = $texts -join "`n"
      if ($text.Length -gt 600) { $text = $text.Substring(0, 600) }
      $found += @{ hwnd = [int64]$cur.NativeWindowHandle; title = "$($cur.Name)"; process = $proc; text = $text; buttons = $buttons; elevated = $elevated }
    } catch { continue }  # it closed while being read
  }
  # A desktop app's own question drawn inside its page: Claude asks there before restarting to
  # update while Claude Code works (live 10/30). Its window stays the app's main one.
  foreach ($w in $windows) {
    try {
      $cur = $w.Current
      if ($cur.IsOffscreen -or $cur.ClassName -ne 'Chrome_WidgetWin_1') { continue }
      $proc = (Get-Process -Id $cur.ProcessId -ErrorAction Stop).ProcessName
      if ($PageDialogApps -notcontains $proc) { continue }
      foreach ($d in $w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Window)))) {
        $name = "$($d.Current.Name)".Trim()
        $buttons = @(Popup-Buttons $d | ForEach-Object { $_.Current.Name.Trim() } | Select-Object -Unique)
        if (-not $name -or $buttons.Count -lt 2) { continue }
        $texts = @($d.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text))) |
          ForEach-Object { "$($_.Current.Name)".Trim() } | Where-Object { $_ } | Select-Object -Unique)
        $text = $texts -join "`n"
        if ($text.Length -gt 600) { $text = $text.Substring(0, 600) }
        $found += @{ hwnd = [int64]$cur.NativeWindowHandle; title = $name; process = $proc; text = $text; buttons = $buttons; page = $true }
      }
    } catch { continue }
  }
  $found += @(Find-ExtensionCards $windows)
  $found += @(Find-CodexQueue $c.codex)
  return $found
}

# A message typed while Codex works waits in a queue above its box, named "<prefix> 1 <...>:
# <the message>", with a steer button (handed to the running turn now) and a delete button
# (home PC 11/6). Listed as a card so the phone can press either; the words come from
# ui_strings' codex entry, passed as $s.
function Codex-QueueGroup($w, $s) {
  $groups = $w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Group)))
  foreach ($g in $groups) {
    if ("$($g.Current.Name)".StartsWith($s.queue_prefix)) { return $g }
  }
  return $null
}

function Find-CodexQueue($s) {
  if (-not $s -or -not $s.queue_prefix) { return @() }
  $w = Find-Window 'codex'
  if (-not $w) { return @() }
  try {
    $g = Codex-QueueGroup $w $s
    if (-not $g) { return @() }
    $text = "$($g.Current.Name)"
    $sep = $text.IndexOf([string]$s.queue_sep)
    if ($sep -ge 0) { $text = $text.Substring($sep + $s.queue_sep.Length).Trim() }
    if ($text.Length -gt 600) { $text = $text.Substring(0, 600) }
    return @(@{ hwnd = [int64]$w.Current.NativeWindowHandle; title = $s.queue_title; process = 'ChatGPT'; text = $text
                buttons = @($s.steer, $s.queue_delete_short); page = $true; queue = $true })
  } catch { return @() }
}

# Presses the steer or delete button beside Codex's queued message. True once the queue is gone.
function Press-CodexQueue($c) {
  $s = $c.codex
  $w = Find-Window 'codex'
  if (-not $w) { Fail 'popup-gone' 'Codex is not open' }
  $g = Codex-QueueGroup $w $s
  if (-not $g) { Fail 'popup-gone' 'the queued message is gone' }
  $wanted = if ($c.button -eq $s.queue_delete_short) { $s.queue_delete } else { $s.steer }
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $parent = $walker.GetParent($g)
  if (-not $parent) { Fail 'not-found' 'the queued message has no parent' }
  $button = @(Any-Buttons $parent | Where-Object { $_.Current.Name.Trim() -eq $wanted }) | Select-Object -First 1
  if (-not $button) { Fail 'not-found' 'no such button beside the queued message' }
  if (-not (Invoke-Element $button)) {
    Bring-Front $w
    Click-Element $w $button 'the queue button'
  }
  for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Milliseconds 250
    if (-not (Codex-QueueGroup $w $s)) { return $true }
  }
  return $false
}

# Claude for Chrome's permission card, in its own window: looked for on its own every second or
# two as well (the request is cancelled when the answer is slow), so this stays cheap: only
# windows with the extension's title are searched.
function Find-ExtensionCards($windows) {
  $found = @()
  foreach ($w in $windows) {
    try {
      $cur = $w.Current
      # Not skipped when covered by another window: the card is still there to answer.
      if ($cur.ClassName -ne 'Chrome_WidgetWin_1' -or -not "$($cur.Name)".StartsWith($ExtensionTitle)) { continue }
      $names = @(Any-Buttons $w | ForEach-Object { $_.Current.Name.Trim() } | Select-Object -Unique)
      if (-not (($names -contains $ExtensionAllow) -and ($names -contains $ExtensionDecline))) { continue }
      # The buttons are drawn before the words (live 10/31): wait up to 2 s for the "wants to"
      # line, so the helper can answer in this same look (a slow answer gets the request cancelled).
      $texts = @()
      for ($try = 0; $try -lt 8; $try++) {
        $texts = @($w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Text))) |
          ForEach-Object { "$($_.Current.Name)".Trim() } | Where-Object { $_ -and $_ -ne $ExtensionAllow -and $_ -ne $ExtensionDecline } | Select-Object -Unique)
        if (@($texts | Where-Object { $_ -match 'wants to' }).Count -gt 0) { break }
        Start-Sleep -Milliseconds 250
      }
      $text = $texts -join "`n"
      if ($text.Length -gt 600) { $text = $text.Substring(0, 600) }
      $proc = 'chrome'
      try { $proc = (Get-Process -Id $cur.ProcessId -ErrorAction Stop).ProcessName } catch { }
      $found += @{ hwnd = [int64]$cur.NativeWindowHandle; title = $ExtensionTitle; process = $proc; text = $text
                   buttons = @($ExtensionAllow, $ExtensionDecline); page = $true }
    } catch { continue }
  }
  return $found
}

# The dialog named $c.title inside the app window $c.hwnd, or $null once it has gone.
function Page-Dialog($c) {
  $w = $null
  try { $w = $AE::FromHandle([IntPtr][int64]$c.hwnd) } catch { return $null }
  try {
    # Claude for Chrome's permission card is the whole extension window (no inner dialog): the
    # window itself, while it still shows the card's buttons.
    if ($c.title -eq $ExtensionTitle) {
      if (-not "$($w.Current.Name)".StartsWith($ExtensionTitle)) { return $null }
      $names = @(Any-Buttons $w | ForEach-Object { $_.Current.Name.Trim() })
      if (($names -contains $ExtensionAllow) -and ($names -contains $ExtensionDecline)) { return $w }
      return $null
    }
    $cond = New-Object System.Windows.Automation.AndCondition(
      (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Window)),
      (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $c.title)))
    return $w.FindFirst($Tree::Descendants, $cond)
  } catch { return $null }
}

# Presses the button named $c.button in the pop-up $c.hwnd, only while that window still has
# the title it was listed with. True when the window has closed within 3 s.
function Press-Popup($c) {
  if ($c.queue) { return Press-CodexQueue $c }
  if ($c.page) {
    $d = Page-Dialog $c
    if (-not $d) { Fail 'popup-gone' 'the dialog is gone' }
    $button = @(Any-Buttons $d | Where-Object { $_.Current.Name.Trim() -eq $c.button }) | Select-Object -First 1
    if (-not $button) { Fail 'not-found' 'no such button in the dialog' }
    # The extension's window may sit under another one: in front first, then the press, and a
    # real click when the press is not taken.
    if ($c.title -eq $ExtensionTitle) { try { Bring-Front $d; Start-Sleep -Milliseconds 150 } catch { } }
    if (-not (Invoke-Element $button)) {
      if ($c.title -ne $ExtensionTitle) { Fail 'press-failed' 'the button did not take the press' }
      Click-Element $d $button 'the card button'
    }
    for ($i = 0; $i -lt 12; $i++) {
      Start-Sleep -Milliseconds 250
      if (-not (Page-Dialog $c)) { return $true }
    }
    return $false
  }
  $w = $null
  try { $w = $AE::FromHandle([IntPtr][int64]$c.hwnd) } catch { }
  if (-not $w) { Fail 'popup-gone' 'the window is gone' }
  try { $title = "$($w.Current.Name)" } catch { Fail 'popup-gone' 'the window is gone' }
  if ($title -ne $c.title) { Fail 'popup-gone' 'the window is gone' }
  $button = @(Popup-Buttons $w | Where-Object { $_.Current.Name.Trim() -eq $c.button }) | Select-Object -First 1
  if (-not $button) {
    $child = @(Dialog-Buttons ([IntPtr][int64]$c.hwnd) | Where-Object { [DeskWin]::Text($_) -eq $c.button }) | Select-Object -First 1
    if (-not $child) { Fail 'not-found' 'no such button in the window' }
    [DeskWin]::Press($child)
  }
  try {
    if ($button -and -not (Invoke-Element $button)) {
      Bring-Front $w
      Click-Element $w $button 'the button'
    }
  } catch {
    # A window of an administrator process refuses this user's UI Automation (UIPI).
    $m = "$($_.Exception.Message)"
    if ($m -match '^DESK:') { throw }
    Fail 'press-failed' "pressing failed: $m"
  }
  $hwnd = [IntPtr][int64]$c.hwnd
  for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Milliseconds 250
    if (-not [DeskWin]::IsWindow($hwnd) -or -not [DeskWin]::IsWindowVisible($hwnd)) { return $true }
  }
  return $false
}

# Home first (the user 12/02: go back to the page that opens a new conversation, pasting
# anywhere else fails). Codex 26.1120 swaps its whole sidebar for its plugins or scheduled page,
# with no new-conversation button (home PC 12/02 17:16, twice not-found); its home button leads
# back to the main view (the last conversation, sidebar and new-conversation button, office
# 12/02). The button only expands (no Invoke), and expanding it through UI Automation did not
# navigate (live 12/02): one real click, window up front first. Only when the new-conversation
# button ($newName) is not on screen. True when the empty new-conversation box shows already.
function Go-Home($w, $s, $newName) {
  if (-not $s.home -or (Find-NewButton $w $newName)) { return $false }
  $h = Find-ByName $w $CT::Button $s.home
  if (-not $h) { return $false }
  if (-not (Invoke-Element $h)) {
    Bring-Front $w
    Start-Sleep -Milliseconds 300
    $h = Find-ByName $w $CT::Button $s.home
    if (-not $h) { return $false }
    Click-Element $w $h 'the home button'
  }
  for ($i = 0; $i -lt 50; $i++) {
    Start-Sleep -Milliseconds 200
    if ($s.new_edit -and (Find-ByName $w $CT::Edit $s.new_edit)) { return $true }
    if (Find-NewButton $w $newName) { Start-Sleep -Milliseconds 500; return $false }
  }
  return $false
}

# The new-conversation button: the one of that name that can be invoked. Claude's composer has an
# add button of the same name that only expands, and it was the only one on screen while
# Claude's sidebar was hidden (office 12/02).
function Find-NewButton($w, $name) {
  $cond = New-Object System.Windows.Automation.AndCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)))
  foreach ($b in $w.FindAll($Tree::Descendants, $cond)) {
    $p = $null
    if ($b.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { return $b }
  }
  return $null
}

# Claude's home (the user 12/02: "Claude too goes home first; it may be covered by its own other
# windows"): its other windows over the main one are minimized (named in the result), and a
# hidden sidebar is shown, whose new button opens the new-conversation page from any page
# (artifacts, scheduled tasks, customize keep the sidebar; office 12/02).
function Claude-Home($w, $s) {
  $moved = @()
  $main = [IntPtr]$w.Current.NativeWindowHandle
  foreach ($h in [DeskWin]::OtherWindows([uint32]$w.Current.ProcessId, $main)) {
    $moved += [DeskWin]::Text($h)
    [DeskWin]::ShowWindow($h, 6) | Out-Null  # SW_MINIMIZE
  }
  if ($s.sidebar -and -not (Find-NewButton $w $s.new)) {
    $t = Find-ByName $w $CT::Button $s.sidebar
    $p = $null
    if ($t -and $t.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) {
      try { $p.Expand() } catch { }
      for ($i = 0; $i -lt 15 -and -not (Find-NewButton $w $s.new); $i++) { Start-Sleep -Milliseconds 200 }
      $moved += 'sidebar'
    }
  }
  return $moved
}

function Run-Command($c) {
  $s = $c.strings
  switch ($c.cmd) {
    'ping' { return @{ ok = $true } }
    # The window in front before an action (a game, home PC 11/14): the helper asks first, before
    # the conversation's link brings the app up, and hands it back to 'restore_front' afterwards.
    'foreground' { return @{ ok = $true; hwnd = [int64][DeskWin]::GetForegroundWindow() } }
    # A window wholly covered by another (Moonlight full screen, home PC 11/15) shows UI Automation
    # no page at all, so its conversation can be neither found nor typed into: up front first.
    'bring_front' {
      $w = Need-Window $c.app
      $how = Force-Front ([IntPtr]$w.Current.NativeWindowHandle) ([uint32]$w.Current.ProcessId) $true
      if (-not $how) { $how = 'refused' }
      return @{ ok = $true; how = $how }
    }
    'restore_front' {
      $h = [IntPtr][int64]$c.hwnd
      if ($h -eq [IntPtr]::Zero -or -not [DeskWin]::IsWindow($h)) { return @{ ok = $true; how = 'gone' } }
      if (-not [DeskWin]::IsWindowVisible($h) -and -not [DeskWin]::IsIconic($h)) { return @{ ok = $true; how = 'hidden' } }
      $owner = Window-Pid $h
      $name = Pid-Name $owner
      $w = Find-Window $c.app
      $appPid = if ($w) { [uint32]$w.Current.ProcessId } else { [uint32]0 }
      if ($owner -eq $appPid -or @('explorer', 'LockApp', 'ShellExperienceHost', 'SearchHost', 'StartMenuExperienceHost') -contains $name) {
        return @{ ok = $true; how = 'skipped' }
      }
      $how = Force-Front $h $appPid $false
      if (-not $how) { $how = 'refused' }
      return @{ ok = $true; how = $how; name = $name }
    }
    'inspect' {
      $w = Find-Window $c.app
      if (-not $w) {
        $usage = $null; $update = $null
        $hidden = if ($s.usage_prefix -or $s.update_prefix) { Find-HiddenWindow $c.app } else { $null }
        if ($hidden) {
          $buttons = $hidden.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))
          foreach ($b in $buttons) {
            $n = $b.Current.Name
            if (-not $n) { continue }
            if (-not $usage -and $s.usage_prefix -and $n.StartsWith($s.usage_prefix)) { $usage = $n }
            if (-not $update -and (Is-UpdateButton $s $n)) { $update = $n }
          }
        }
        return @{ ok = $true; window = $false; usage = $usage; update = $update }
      }
      $prompt = Get-Prompt $w $s
      $edit = Find-ByName $w $CT::Edit $s.edit
      # The composer's model and usage buttons, in one pass over the buttons (Claude only).
      $model = $null; $usage = $null; $mode = $null; $running = $false; $update = $null
      if ($s.model_prefix -or $s.usage_prefix -or $s.modes -or $s.stop -or $s.update_prefix) {
        $buttons = $w.FindAll($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)))
        foreach ($b in $buttons) {
          $n = $b.Current.Name
          if (-not $model -and $s.model_prefix -and $n.StartsWith($s.model_prefix)) { $model = $n }
          if (-not $usage -and $s.usage_prefix -and $n.StartsWith($s.usage_prefix)) { $usage = $n }
          if (-not $update -and (Is-UpdateButton $s $n)) { $update = $n }
          if (-not $mode -and $s.modes -and -not $s.permission_button) {
            $mn = Mode-Name $s $n
            if (@($s.modes) -contains $mn) { $mode = $mn }
            else { foreach ($m in @($s.modes)) { if (-not $mode -and (@(Mode-Spellings $s $m) -contains $mn)) { $mode = $m } } }
          }
          if ($s.stop -and $n -eq $s.stop) { $running = $true }
        }
      }
      # The message box's help text: Claude puts its suggested next message there (the grey text
      # Tab accepts; asked 11/18 to show it on the phone and take it like Tab).
      # Claude's suggestion itself is drawn as the placeholder, out of reach (live 11/18): the help
      # text then goes empty, and the helper reads the box with OCR (suggestion_ocr.ps1).
      $hint = if ($edit) { $edit.Current.HelpText } else { $null }
      $boxEmpty = if ($edit) { [string]::IsNullOrWhiteSpace((Box-Text $edit)) } else { $null }
      return @{ ok = $true; window = $true; docs = @(Get-Docs $w); edit = [bool]$edit; prompt = $prompt
        model = $model; usage = $usage; mode = $mode; running = $running; update = $update; hint = $hint
        boxEmpty = $boxEmpty; hwnd = [int64]$w.Current.NativeWindowHandle }
    }
    'model' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      if ($c.app -eq 'codex') { return @{ ok = $true; how = (Set-CodexModel $w $page $s $c.model) } }
      return @{ ok = $true; how = (Set-Model $w $page $s $c.model) }
    }
    'effort' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      if ($c.app -eq 'codex') { return @{ ok = $true; how = (Set-CodexEffort $w $page $s $c.effort) } }
      return @{ ok = $true; how = (Set-Effort $w $page $s $c.effort) }
    }
    'mode' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      if ($c.app -eq 'codex') { return @{ ok = $true; how = (Set-CodexMode $w $page $s $c.mode) } }
      return @{ ok = $true; how = (Set-ClaudeMode $w $page $s $c.mode) }
    }
    'press_update' {
      # The app's own update button (Claude "restart to update", Codex "update"), in its window
      # or its hidden one; Codex then asks again in a dialog whose button has the same name.
      $w = Find-Window $c.app
      if (-not $w) { $w = Find-HiddenWindow $c.app }
      if (-not $w) { Fail 'app-not-running' 'window not found' }
      $b = Find-InApp $w $CT::Button $c.name
      if (-not $b) { Fail 'not-found' 'no update button' }
      if (-not (Invoke-Element $b)) { Fail 'not-invokable' 'the update button has no invoke pattern' }
      if (-not $c.confirm) { return @{ ok = $true; how = 'invoke' } }
      for ($i = 0; $i -lt 16; $i++) {
        Start-Sleep -Milliseconds 250
        $cond = New-Object System.Windows.Automation.AndCondition(
          (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)),
          (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $c.confirm)))
        $roots = @($w) + @($AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition) |
          Where-Object { $_.Current.ProcessId -eq $w.Current.ProcessId -and -not (Same-Element $_ $w) })
        foreach ($root in $roots) {
          foreach ($e in $root.FindAll($Tree::Descendants, $cond)) {
            if (-not (Same-Element $e $b) -and (Invoke-Element $e)) { return @{ ok = $true; how = 'confirmed' } }
          }
        }
      }
      Fail 'update-failed' 'the update was not confirmed'
    }
    'fast' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      return @{ ok = $true; how = (Set-CodexFast $w $page $s ([bool]$c.on)) }
    }
    'stop' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      return @{ ok = $true; how = (Stop-Turn $w $page $s) }
    }
    'usage_card' {
      $w = Find-Window $c.app
      if (-not $w) { $w = Find-HiddenWindow $c.app }
      if (-not $w) { Fail 'app-not-running' 'window not found' }
      $card = Read-UsageCard $w $s
      return @{ ok = $true; rows = @($card.rows); how = $card.how }
    }
    'docs' {
      $w = Find-Window $c.app
      if (-not $w) { return @{ ok = $true; window = $false; docs = @() } }
      return @{ ok = $true; window = $true; docs = @(Get-Docs $w) }
    }
    'invoke' {
      $w = Need-Window $c.app
      $null = Need-Doc $w $c.doc
      $b = Find-ByName $w $CT::Button $c.name
      if (-not $b) { Fail 'not-found' "button not found" }
      if (-not (Invoke-Element $b)) { Fail 'not-invokable' 'button has no invoke pattern' }
      return @{ ok = $true }
    }
    'invoke_title' {
      # The sidebar entry: "<title>" or "<title> <note>", but not "<title> <suffix of its menu>".
      # Claude 19.39 (2026-12-19) made the entry a hyperlink ("<title> <where it runs>") instead of
      # a button; both are looked for.
      $w = Need-Window $c.app
      $hits = @()
      $entry = New-Object System.Windows.Automation.OrCondition(
        (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)),
        (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Hyperlink)))
      foreach ($b in $w.FindAll($Tree::Descendants, $entry)) {
        $n = $b.Current.Name
        if ($n -eq $c.title -or ($n.StartsWith($c.title + ' ') -and -not ($n.Substring($c.title.Length + 1) -match $s.menu_suffix))) { $hits += $b }
      }
      if ($hits.Count -eq 0) { Fail 'title-mismatch' 'no sidebar entry with this title' }
      if ($hits.Count -ne 1) { Fail 'duplicate-title' ("sidebar entries with this title: " + $hits.Count) }
      if (-not (Invoke-Element $hits[0])) { Fail 'not-invokable' 'the sidebar entry has no invoke pattern' }
      return @{ ok = $true }
    }
    'send' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      $replaced = Paste-Send $w $page $s.edit $c.text @($c.images)
      # Codex at work keeps the message in its queue (a card with a steer button follows).
      $queued = $false
      if ($c.app -eq 'codex' -and $s.queue_prefix) {
        Start-Sleep -Milliseconds 500
        try { $queued = [bool](Codex-QueueGroup $w $s) } catch { }
      }
      return @{ ok = $true; replaced = "$replaced"; queued = $queued }
    }
    'popups' { return @{ ok = $true; popups = @(Find-Popups $c) } }
    'extension' {
      $windows = @($AE::RootElement.FindAll($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition))
      return @{ ok = $true; popups = @(Find-ExtensionCards $windows) }
    }
    'press_popup' { return @{ ok = $true; gone = (Press-Popup $c) } }
    'probe' {
      # The self-check's look at one app (see Probe-Typing): read-only unless type/menus are set.
      $w = Need-Window $c.app
      $r = [ordered]@{ ok = $true; docs = @(Get-Docs $w) }
      $editName = $s.edit
      $edit = Find-ByName $w $CT::Edit $s.edit
      if (-not $edit -and $s.new_edit) { $edit = Find-ByName $w $CT::Edit $s.new_edit; if ($edit) { $editName = $s.new_edit } }
      $r.edit = [bool]$edit
      $r.editName = $editName
      $model = Prefixed-Button $w $s.model_prefix
      $r.model = if ($model) { $model.Current.Name } else { $null }
      if ($s.usage_prefix) { $u = Prefixed-Button $w $s.usage_prefix; $r.usage = if ($u) { $u.Current.Name } else { $null } }
      $r.newButton = [bool](Find-ByName $w $CT::Button $s.new)
      $r.running = [bool]($s.stop -and (Find-ByName $w $CT::Button $s.stop))
      # A window in front that will not give way (a game, Moonlight) is not a changed app: reported
      # as an error of that step, which the helper counts as not tested (home PC 11/15).
      if ($c.type -and $edit -and -not $r.running) {
        try { $r.typed = Probe-Typing $w $edit $editName $c.text }
        catch { $r.typed = @{ ok = $false; error = (("$_" -replace '^DESK:', '') -split ':', 2)[0]; detail = "$_" } }
      }
      if ($c.menus -and $model -and -not $r.running) {
        try { $r.menu = Probe-ModelMenu $w $s $c.app $model }
        catch { $r.menu = @{ error = ("$_" -replace '^DESK:', '') } }
      }
      return $r
    }
    'go_home' {
      $w = Need-Window $c.app
      $fresh = [bool]($s.new_edit -and (Find-ByName $w $CT::Edit $s.new_edit))
      if (-not $fresh) { $fresh = Go-Home $w $s $s.new }
      $homed = if ($c.app -eq 'claude') { @(Claude-Home $w $s) } else { @() }
      return @{ ok = $true; fresh = $fresh; homed = $homed; newButton = [bool](Find-NewButton $w $s.new); docs = @(Get-Docs $w) }
    }
    'new_send' {
      $w = Need-Window $c.app
      # Already on an empty new-conversation page (Codex shows its own box there): use it.
      $fresh = $s.new_edit -and (Find-ByName $w $CT::Edit $s.new_edit)
      if (-not $fresh) { $fresh = Go-Home $w $s $c.name }
      $homed = if ($c.app -eq 'claude') { @(Claude-Home $w $s) } else { @() }
      if (-not $fresh) {
        $before = @(Get-Docs $w)
        $b = Find-NewButton $w $c.name
        if (-not $b) { Fail 'not-found' 'new conversation button not found' }
        if (-not (Invoke-Element $b)) { Fail 'not-invokable' 'new conversation button has no invoke pattern' }
        $changed = $false
        for ($i = 0; $i -lt 25; $i++) {
          Start-Sleep -Milliseconds 200
          $now = @(Get-Docs $w)
          if (($now -join '|') -ne ($before -join '|')) { $changed = $true; break }
          # Codex 26.1111 titles every page that is not a conversation "ChatGPT" (home PC 11/15): from
          # such a page the title stays; its empty new-conversation box shows the switch.
          if ($s.new_edit -and $i -ge 2 -and (Find-ByName $w $CT::Edit $s.new_edit)) { $changed = $true; break }
        }
        if (-not $changed) { Fail 'title-mismatch' 'the new conversation did not open' }
      }
      Start-Sleep -Milliseconds 1500
      # The model and effort for the new conversation are picked on its empty page, before the
      # first message (the phone's new-conversation sheet, 11/8); each returns 'already' or how.
      $picked = @{}
      if ($c.model) {
        $picked.model = if ($c.app -eq 'codex') { Set-CodexModel $w $w $s $c.model } else { Set-Model $w $w $s $c.model }
      }
      if ($c.effort) {
        $picked.effort = if ($c.app -eq 'codex') { Set-CodexEffort $w $w $s $c.effort } else { Set-Effort $w $w $s $c.effort }
      }
      if ($c.mode) {
        $picked.mode = if ($c.app -eq 'codex') { Set-CodexMode $w $w $s $c.mode } else { Set-ClaudeMode $w $w $s $c.mode }
      }
      # Codex names its new-conversation box differently from a conversation's (read live 10/27).
      $editName = $s.edit
      if ($s.new_edit -and (Find-ByName $w $CT::Edit $s.new_edit)) { $editName = $s.new_edit }
      # Photos from the phone's new-conversation sheet go first, as in a conversation (11/14).
      Paste-Send $w $w $editName $c.text @($c.images)
      return @{ ok = $true; docs = @(Get-Docs $w); picked = $picked; homed = $homed }
    }
    'answer' {
      $w = Need-Window $c.app
      $null = Need-Doc $w $c.doc
      $prompt = Get-Prompt $w $s
      if (-not $prompt -or $prompt.text -ne $c.expect) { Fail 'prompt-changed' 'the question on screen changed' }
      if ($c.decision -eq 'deny') {
        $b = Find-ByName $w $CT::Button $s.deny
        if (-not (Invoke-Element $b)) { Fail 'not-invokable' 'deny has no invoke pattern' }
        return @{ ok = $true; how = 'invoke' }
      }
      if ($c.app -eq 'codex') {
        # A computer-use approval has no "allow once": its narrowest allow is "allow this
        # conversation" (allow_conversation); "always allow" is never pressed from the phone (home PC 11/19).
        $b = Find-ByName $w $CT::Button $s.allow_once
        if (-not $b -and $s.allow_conversation) { $b = Find-ByName $w $CT::Button $s.allow_conversation }
        if (-not $b -or -not (Invoke-Element $b)) { Fail 'not-invokable' 'allow once not invokable' }
        return @{ ok = $true; how = 'invoke' }
      }
      return @{ ok = $true; how = (Claude-AllowOnce $w $s) }
    }
    'cards_on_screen' {
      # Reads only: which of the given questions a Codex card on the page asks (the helper drops a
      # card closed on the PC, which writes nothing to the conversation's file).
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      $found = @()
      foreach ($q in @($c.questions)) { $found += [bool](Find-CodexCard $page $s $q) }
      # A card with other pages may ask one on a page not shown: only turning the pages would
      # tell (office 12/22: the phone's card was the second page).
      $box = Codex-CardBox $page $s
      $paged = [bool]($box -and (Codex-CardPaged $box $s))
      # The message box shows the page is drawn: no card and no box is no answer.
      $edit = [bool](Find-ByName $w $CT::Edit $s.edit)
      return @{ ok = $true; found = $found; paged = $paged; edit = $edit }
    }
    'skip_question' {
      # Codex's card has its own skip button, one question at a time (live 11/22: previous, next,
      # dismiss, skip, next step). Pressed through UI Automation; the window need not be in front.
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      if (-not $s.skip) { Fail 'not-supported' 'no skip button known' }
      $hows = @()
      foreach ($q in @($c.questions)) {
        $card = $null
        for ($i = 0; $i -lt 12 -and -not $card; $i++) {
          $card = Find-CodexCard $page $s $q
          if (-not $card) { Start-Sleep -Milliseconds 250 }
        }
        if (-not $card) { $card = Find-CodexCardPaged $page $s $q }
        if (-not $card) { continue }  # skipping an earlier question may have ended the card
        $skip = Find-ByName $card $CT::Button $s.skip
        if (-not $skip) { Fail 'not-found' "no '$($s.skip)' button on the card" }
        if (-not (Invoke-Element $skip)) { Fail 'toggle-failed' "'$($s.skip)' could not be pressed" }
        $hows += 'invoke'
        if (-not (Codex-Card-Gone $page $s $q 2500)) { Fail 'toggle-failed' "the question stayed after '$($s.skip)'" }
      }
      if (-not $hows.Count) { Fail 'question-changed' 'the question is not on screen' }
      return @{ ok = $true; how = ($hows -join ',') }
    }
    'choose' {
      $w = Need-Window $c.app
      $page = Need-Doc $w $c.doc
      if ($c.app -eq 'codex') { return @{ ok = $true; how = (Answer-CodexQuestions $w $page $s @($c.questions)) } }
      return @{ ok = $true; how = (Answer-Questions $w $page $s @($c.questions)) }
    }
    default { Fail 'bad-command' "unknown command" }
  }
}

[Console]::InputEncoding = [Text.Encoding]::ASCII
while ($true) {
  $line = [Console]::In.ReadLine()
  if ($null -eq $line) { break }
  if (-not $line.Trim()) { continue }
  $script:Target = $null; $script:TargetPid = $null; $script:Minimized = $null; $script:FrontHow = $null
  try {
    $c = $line | ConvertFrom-Json
    $result = Run-Command $c
    # How the window came up when the plain way was refused (logged by the helper).
    if ($script:FrontHow -and $script:FrontHow -ne 'plain' -and $result -is [hashtable]) { $result.front = $script:FrontHow }
    Out-Json $result
  } catch {
    $m = "$($_.Exception.Message)"
    if ($m -match '^DESK:([a-z-]+):(.*)$') { Out-Json @{ ok = $false; error = $Matches[1]; message = $Matches[2] } }
    else { Out-Json @{ ok = $false; error = 'worker-error'; message = $m } }
  }
}
