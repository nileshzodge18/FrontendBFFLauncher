# ── GPP Frontend & BFF Launcher ──
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# ── Custom Rounded Panel Class ──
Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
public class RoundedPanel2 : Panel {
    public int Radius { get; set; }
    public Color BorderColor { get; set; }
    public RoundedPanel2() { Radius = 16; BorderColor = Color.FromArgb(55,55,65); SetStyle(ControlStyles.AllPaintingInWmPaint|ControlStyles.UserPaint|ControlStyles.DoubleBuffer,true); }
    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var r = new Rectangle(0,0,Width-1,Height-1);
        var path = new GraphicsPath();
        path.AddArc(r.X, r.Y, Radius, Radius, 180, 90);
        path.AddArc(r.Right-Radius, r.Y, Radius, Radius, 270, 90);
        path.AddArc(r.Right-Radius, r.Bottom-Radius, Radius, Radius, 0, 90);
        path.AddArc(r.X, r.Bottom-Radius, Radius, Radius, 90, 90);
        path.CloseFigure();
        using(var b = new SolidBrush(BackColor)) g.FillPath(b, path);
        using(var p = new Pen(BorderColor, 1)) g.DrawPath(p, path);
    }
}
"@

# ══════════════════════════════════════════════
# ── VERSION CONFIG ──
# ══════════════════════════════════════════════
$versions = @(
    @{
        Label   = "GPP 4.7.0"
        BFF     = "C:\Workspace\SP\new_bff_frontend_setup\bff\FUSIONPAYMENTS-fgpp-bff"
        UI      = "C:\Workspace\SP\Frontend\UI-fgpp-frontend"
        BFFPort = 3000
        UIPort  = 9001
        Color   = [System.Drawing.Color]::FromArgb(99, 102, 241)
    }
    @{
        Label   = "GPP 4.6.24"
        BFF     = "C:\Workspace\SP\Frontend\bff-4.6.24\FUSIONPAYMENTS-fgpp-bff"
        UI      = "C:\Workspace\SP\Frontend\frontend-4.6.24\UI-fgpp-frontend"
        BFFPort = 3000
        UIPort  = 9001
        Color   = [System.Drawing.Color]::FromArgb(245, 158, 11)
    }
)

# ══════════════════════════════════════════════
# ── COLOR PALETTE ──
# ══════════════════════════════════════════════
$colBg         = [System.Drawing.Color]::FromArgb(18, 18, 24)
$colCard       = [System.Drawing.Color]::FromArgb(30, 31, 40)
$colCardBorder = [System.Drawing.Color]::FromArgb(50, 52, 65)
$colText       = [System.Drawing.Color]::FromArgb(226, 232, 240)
$colTextDim    = [System.Drawing.Color]::FromArgb(148, 163, 184)
$colGreen      = [System.Drawing.Color]::FromArgb(34, 197, 94)
$colRed        = [System.Drawing.Color]::FromArgb(239, 68, 68)
$colAmber      = [System.Drawing.Color]::FromArgb(245, 158, 11)
$colLogBg      = [System.Drawing.Color]::FromArgb(15, 15, 20)
$colLogText    = [System.Drawing.Color]::FromArgb(52, 211, 153)
$colBtnGreenDk = [System.Drawing.Color]::FromArgb(22, 163, 74)
$colBtnRedDk   = [System.Drawing.Color]::FromArgb(185, 28, 28)
$colOrange     = [System.Drawing.Color]::FromArgb(234, 88, 12)
$colCyan       = [System.Drawing.Color]::FromArgb(6, 182, 212)

# ══════════════════════════════════════════════
# ── PROCESS TRACKING ──
# ══════════════════════════════════════════════
$script:bffPid = $null
$script:uiPid  = $null
$script:selectedVersion = $null

# ══════════════════════════════════════════════
# ── PORT CHECK ──
# ══════════════════════════════════════════════
function Test-PortOpen([int]$port) {
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $ar = $tcp.BeginConnect("localhost", $port, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne(1500)
        if ($ok) { try { $tcp.EndConnect($ar) } catch { $tcp.Close(); return $false } }
        $tcp.Close()
        return $ok
    } catch { return $false }
}

# ── Check if port is owned by a process we launched ──
function Test-ManagedProcess([int]$port, [int]$trackedPid) {
    if (-not $trackedPid) { return $false }
    try {
        $proc = Get-Process -Id $trackedPid -ErrorAction SilentlyContinue
        if (-not $proc) { return $false }
        $conns = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
        foreach ($c in $conns) {
            $ownerPid = $c.OwningProcess
            if ($ownerPid -eq $trackedPid) { return $true }
            # Walk up the full ancestor chain (up to 8 levels) to find our tracked PID
            try {
                $currentPid = $ownerPid
                for ($depth = 0; $depth -lt 8; $depth++) {
                    $currentProc = Get-CimInstance Win32_Process -Filter "ProcessId = $currentPid" -ErrorAction SilentlyContinue
                    if (-not $currentProc) { break }
                    if ($currentProc.ParentProcessId -eq $trackedPid) { return $true }
                    if ($currentProc.ParentProcessId -eq 0 -or $currentProc.ParentProcessId -eq $currentPid) { break }
                    $currentPid = $currentProc.ParentProcessId
                }
            } catch { }
        }
    } catch { }
    return $false
}

# ── Kill managed process tree + port listeners ──
function Stop-ManagedProcess([int]$port, [int]$trackedPid) {
    if ($trackedPid) {
        try {
            Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq $trackedPid } | ForEach-Object {
                Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq $_.ProcessId } | ForEach-Object {
                    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
                }
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
            Stop-Process -Id $trackedPid -Force -ErrorAction SilentlyContinue
        } catch { }
        try {
            $conns = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
            foreach ($c in $conns) { Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue }
        } catch { }
    }
}

# ── Force kill anything on a port ──
function Stop-AnyOnPort([int]$port) {
    try {
        $conns = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
        foreach ($c in $conns) { Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue }
    } catch { }
}

# ══════════════════════════════════════════════
# ── VERSION SELECTOR DIALOG ──
# ══════════════════════════════════════════════
$selForm = New-Object System.Windows.Forms.Form
$selForm.Text = "  Select GPP Version"
$selForm.Size = New-Object System.Drawing.Size(500, 400)
$selForm.StartPosition = "CenterScreen"
$selForm.FormBorderStyle = "FixedDialog"
$selForm.MaximizeBox = $false
$selForm.MinimizeBox = $false
$selForm.BackColor = $colBg
$selForm.ForeColor = $colText
$selForm.Font = New-Object System.Drawing.Font("Segoe UI", 10)

$lblSelTitle = New-Object System.Windows.Forms.Label
$lblSelTitle.Text = "BFF"
$lblSelTitle.Font = New-Object System.Drawing.Font("Segoe UI Black", 20)
$lblSelTitle.ForeColor = [System.Drawing.Color]::FromArgb(99, 102, 241)
$lblSelTitle.AutoSize = $true
$lblSelTitle.Location = New-Object System.Drawing.Point(22, 14)
$selForm.Controls.Add($lblSelTitle)

$lblSelTitle2 = New-Object System.Windows.Forms.Label
$lblSelTitle2.Text = "Frontend Launcher"
$lblSelTitle2.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 18)
$lblSelTitle2.ForeColor = $colText
$lblSelTitle2.AutoSize = $true
$lblSelTitle2.Location = New-Object System.Drawing.Point(80, 18)
$selForm.Controls.Add($lblSelTitle2)

$lblChoose = New-Object System.Windows.Forms.Label
$lblChoose.Text = "Choose a GPP version:"
$lblChoose.Font = New-Object System.Drawing.Font("Segoe UI", 11)
$lblChoose.ForeColor = $colTextDim
$lblChoose.AutoSize = $true
$lblChoose.Location = New-Object System.Drawing.Point(24, 65)
$selForm.Controls.Add($lblChoose)

$yOffset = 105
foreach ($v in $versions) {
    $btnV = New-Object System.Windows.Forms.Button
    $btnV.Text = "  $($v.Label)"
    $btnV.Size = New-Object System.Drawing.Size(440, 55)
    $btnV.Location = New-Object System.Drawing.Point(22, $yOffset)
    $btnV.FlatStyle = "Flat"
    $btnV.FlatAppearance.BorderSize = 1
    $btnV.FlatAppearance.BorderColor = $v.Color
    $btnV.BackColor = $colCard
    $btnV.ForeColor = [System.Drawing.Color]::White
    $btnV.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 13)
    $btnV.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnV.TextAlign = "MiddleLeft"
    $btnV.Tag = $v
    $btnV.Add_Click({
        $script:selectedVersion = $this.Tag
        $selForm.DialogResult = "OK"
        $selForm.Close()
    })
    $btnV.Add_MouseEnter({ $this.BackColor = $this.FlatAppearance.BorderColor })
    $btnV.Add_MouseLeave({ $this.BackColor = [System.Drawing.Color]::FromArgb(30, 31, 40) })
    $selForm.Controls.Add($btnV)
    $yOffset += 65
}
$selForm.Size = New-Object System.Drawing.Size(500, ($yOffset + 40))

$selResult = $selForm.ShowDialog()
if ($selResult -ne "OK" -or -not $script:selectedVersion) { exit }

$ver = $script:selectedVersion
$accent = $ver.Color
$accentLt = [System.Drawing.Color]::FromArgb(
    [Math]::Min($accent.R + 30, 255),
    [Math]::Min($accent.G + 38, 255),
    [Math]::Min($accent.B + 7, 255)
)

# ══════════════════════════════════════════════
# ── MAIN FORM ──
# ══════════════════════════════════════════════
$form = New-Object System.Windows.Forms.Form
$form.Text = "  Frontend & BFF Launcher  -  $($ver.Label)"
$form.Size = New-Object System.Drawing.Size(620, 500)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedSingle"
$form.MaximizeBox = $false
$form.BackColor = $colBg
$form.ForeColor = $colText
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

# ── Header Bar ──
$pnlHeader = New-Object System.Windows.Forms.Panel
$pnlHeader.Dock = "Top"
$pnlHeader.Height = 56
$pnlHeader.BackColor = [System.Drawing.Color]::FromArgb(24, 24, 32)
$form.Controls.Add($pnlHeader)

$lblIcon = New-Object System.Windows.Forms.Label
$lblIcon.Text = "BFF"
$lblIcon.Font = New-Object System.Drawing.Font("Segoe UI Black", 18)
$lblIcon.ForeColor = $accent
$lblIcon.Location = New-Object System.Drawing.Point(16, 10)
$lblIcon.AutoSize = $true
$pnlHeader.Controls.Add($lblIcon)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "Frontend Launcher"
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 17)
$lblTitle.ForeColor = $colText
$lblTitle.AutoSize = $true
$lblTitle.Location = New-Object System.Drawing.Point(76, 11)
$pnlHeader.Controls.Add($lblTitle)

$lblEnvBadge = New-Object System.Windows.Forms.Label
$lblEnvBadge.Text = "  $($ver.Label)  "
$lblEnvBadge.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 11)
$lblEnvBadge.ForeColor = [System.Drawing.Color]::White
$lblEnvBadge.BackColor = $accent
$lblEnvBadge.AutoSize = $true
$lblEnvBadge.Location = New-Object System.Drawing.Point(380, 16)
$pnlHeader.Controls.Add($lblEnvBadge)



$pnlAccentLine = New-Object System.Windows.Forms.Panel
$pnlAccentLine.Height = 2
$pnlAccentLine.Dock = "Top"
$pnlAccentLine.BackColor = $accent
$form.Controls.Add($pnlAccentLine)
$pnlAccentLine.BringToFront()

# ── Services Card ──
$cardServices = New-Object RoundedPanel2
$cardServices.Location = New-Object System.Drawing.Point(20, 72)
$cardServices.Size = New-Object System.Drawing.Size(570, 130)
$cardServices.BackColor = $colCard
$cardServices.BorderColor = $colCardBorder
$form.Controls.Add($cardServices)

$lblSvcHeader = New-Object System.Windows.Forms.Label
$lblSvcHeader.Text = "  Components  ($($ver.Label))"
$lblSvcHeader.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 11)
$lblSvcHeader.ForeColor = $accentLt
$lblSvcHeader.AutoSize = $true
$lblSvcHeader.Location = New-Object System.Drawing.Point(10, 8)
$cardServices.Controls.Add($lblSvcHeader)

# ── ListView (same as Gateway Service Manager) ──
$colNormalBg   = [System.Drawing.Color]::FromArgb(22, 22, 30)
$colExternalBg = [System.Drawing.Color]::FromArgb(12, 32, 38)

$lv = New-Object System.Windows.Forms.ListView
$lv.View = "Details"
$lv.FullRowSelect = $true
$lv.GridLines = $false
$lv.Location = New-Object System.Drawing.Point(10, 34)
$lv.Size = New-Object System.Drawing.Size(550, 86)
$lv.BackColor = $colNormalBg
$lv.ForeColor = $colText
$lv.Font = New-Object System.Drawing.Font("Cascadia Mono,Consolas", 10)
$lv.HeaderStyle = "Nonclickable"
$lv.BorderStyle = "None"
$lv.Columns.Add("#", 28)            | Out-Null
$lv.Columns.Add("Component", 140)   | Out-Null
$lv.Columns.Add("Port", 50)         | Out-Null
$lv.Columns.Add("Status", 100)      | Out-Null
$lv.Columns.Add("Info", 110)        | Out-Null
$lv.Columns.Add("Actions", 100)     | Out-Null
$cardServices.Controls.Add($lv)

# BFF row
$itemBff = New-Object System.Windows.Forms.ListViewItem("1")
$itemBff.SubItems.Add("BFF Service")  | Out-Null
$itemBff.SubItems.Add($ver.BFFPort.ToString()) | Out-Null
$itemBff.SubItems.Add("Unknown")      | Out-Null
$itemBff.SubItems.Add("")             | Out-Null
$itemBff.SubItems.Add("")             | Out-Null
$lv.Items.Add($itemBff) | Out-Null

# UI row
$itemUi = New-Object System.Windows.Forms.ListViewItem("2")
$itemUi.SubItems.Add("Frontend UI")   | Out-Null
$itemUi.SubItems.Add($ver.UIPort.ToString()) | Out-Null
$itemUi.SubItems.Add("Unknown")       | Out-Null
$itemUi.SubItems.Add("")              | Out-Null
$itemUi.SubItems.Add("")              | Out-Null
$lv.Items.Add($itemUi) | Out-Null

# ── Per-Row Start / Stop Buttons (inside ListView like Gateway) ──
$lvHeaderHeight = 22
$rowHeight = 0
if ($lv.Items.Count -gt 0) {
    $rect = $lv.Items[0].Bounds
    $rowHeight = $rect.Height
}
if ($rowHeight -lt 18) { $rowHeight = 20 }

$actionsColX = 0
for ($c = 0; $c -lt 5; $c++) { $actionsColX += $lv.Columns[$c].Width }

# BFF buttons
$btnStartBff = New-Object System.Windows.Forms.Button
$btnStartBff.Text = "Start"
$btnStartBff.Size = New-Object System.Drawing.Size(90, ($rowHeight - 2))
$btnStartBff.Location = New-Object System.Drawing.Point(($actionsColX + 4), ($lvHeaderHeight + 2))
$btnStartBff.FlatStyle = "Flat"
$btnStartBff.FlatAppearance.BorderSize = 0
$btnStartBff.BackColor = $colBtnGreenDk
$btnStartBff.ForeColor = [System.Drawing.Color]::White
$btnStartBff.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8)
$btnStartBff.Cursor = [System.Windows.Forms.Cursors]::Hand
$lv.Controls.Add($btnStartBff)

$btnStopBff = New-Object System.Windows.Forms.Button
$btnStopBff.Text = "Stop"
$btnStopBff.Size = New-Object System.Drawing.Size(90, ($rowHeight - 2))
$btnStopBff.Location = New-Object System.Drawing.Point(($actionsColX + 4), ($lvHeaderHeight + 2))
$btnStopBff.FlatStyle = "Flat"
$btnStopBff.FlatAppearance.BorderSize = 0
$btnStopBff.BackColor = $colBtnRedDk
$btnStopBff.ForeColor = [System.Drawing.Color]::White
$btnStopBff.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8)
$btnStopBff.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnStopBff.Visible = $false
$lv.Controls.Add($btnStopBff)

# UI buttons
$btnStartUi = New-Object System.Windows.Forms.Button
$btnStartUi.Text = "Start"
$btnStartUi.Size = New-Object System.Drawing.Size(90, ($rowHeight - 2))
$btnStartUi.Location = New-Object System.Drawing.Point(($actionsColX + 4), ($lvHeaderHeight + $rowHeight + 2))
$btnStartUi.FlatStyle = "Flat"
$btnStartUi.FlatAppearance.BorderSize = 0
$btnStartUi.BackColor = $colBtnGreenDk
$btnStartUi.ForeColor = [System.Drawing.Color]::White
$btnStartUi.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8)
$btnStartUi.Cursor = [System.Windows.Forms.Cursors]::Hand
$lv.Controls.Add($btnStartUi)

$btnStopUi = New-Object System.Windows.Forms.Button
$btnStopUi.Text = "Stop"
$btnStopUi.Size = New-Object System.Drawing.Size(90, ($rowHeight - 2))
$btnStopUi.Location = New-Object System.Drawing.Point(($actionsColX + 4), ($lvHeaderHeight + $rowHeight + 2))
$btnStopUi.FlatStyle = "Flat"
$btnStopUi.FlatAppearance.BorderSize = 0
$btnStopUi.BackColor = $colBtnRedDk
$btnStopUi.ForeColor = [System.Drawing.Color]::White
$btnStopUi.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8)
$btnStopUi.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnStopUi.Visible = $false
$lv.Controls.Add($btnStopUi)

# ── Bottom Action Buttons ──
function New-ModernButton([string]$text, [System.Drawing.Color]$bgColor, [int]$x) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x, 216)
    $btn.Size = New-Object System.Drawing.Size(130, 40)
    $btn.BackColor = $bgColor
    $btn.ForeColor = [System.Drawing.Color]::White
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
    $btn.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btn)
    return $btn
}

$btnStartAll   = New-ModernButton "$([char]0x25B6)  Start Both"   $colGreen   20
$btnStopAll    = New-ModernButton "$([char]0x25A0)  Stop Both"    $colRed     160
$btnRestartAll = New-ModernButton "$([char]0x21BB)  Restart Both" $colOrange  300
$btnRefresh    = New-ModernButton "$([char]0x21BB)  Refresh"      $accent     440

# ── Auto-Monitor Button ──
$btnMonitor = New-Object System.Windows.Forms.Button
$btnMonitor.Text = "  Auto-Monitor OFF"
$btnMonitor.Location = New-Object System.Drawing.Point(20, 266)
$btnMonitor.Size = New-Object System.Drawing.Size(190, 36)
$btnMonitor.FlatStyle = "Flat"
$btnMonitor.FlatAppearance.BorderSize = 1
$btnMonitor.FlatAppearance.BorderColor = $accent
$btnMonitor.BackColor = $colCard
$btnMonitor.ForeColor = $accent
$btnMonitor.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
$btnMonitor.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnMonitor.TextAlign = "MiddleCenter"
$script:monitorEnabled = $false
$form.Controls.Add($btnMonitor)

# ── Log Card ──
$cardLog = New-Object RoundedPanel2
$cardLog.Location = New-Object System.Drawing.Point(20, 312)
$cardLog.Size = New-Object System.Drawing.Size(570, 140)
$cardLog.BackColor = $colCard
$cardLog.BorderColor = $colCardBorder
$form.Controls.Add($cardLog)

$lblLogHeader = New-Object System.Windows.Forms.Label
$lblLogHeader.Text = "  Activity Log"
$lblLogHeader.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 11)
$lblLogHeader.ForeColor = $accentLt
$lblLogHeader.AutoSize = $true
$lblLogHeader.Location = New-Object System.Drawing.Point(10, 6)
$cardLog.Controls.Add($lblLogHeader)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ScrollBars = "Vertical"
$txtLog.ReadOnly = $true
$txtLog.Location = New-Object System.Drawing.Point(10, 30)
$txtLog.Size = New-Object System.Drawing.Size(550, 100)
$txtLog.BackColor = $colLogBg
$txtLog.ForeColor = $colLogText
$txtLog.Font = New-Object System.Drawing.Font("Cascadia Mono,Consolas", 9)
$txtLog.BorderStyle = "None"
$cardLog.Controls.Add($txtLog)

function Add-Log([string]$msg) {
    $ts = Get-Date -Format "hh:mm:ss tt"
    $txtLog.AppendText("[$ts] $msg`r`n")
}

# ══════════════════════════════════════════════
# ── STATUS UPDATE (port-based like Gateway) ──
# ══════════════════════════════════════════════
function Update-ComponentStatus {
    $now = Get-Date -Format "MM/dd hh:mm:ss tt"

    # BFF (index 0)
    $bffAlive = Test-PortOpen $ver.BFFPort
    if ($bffAlive) {
        $bffManaged = Test-ManagedProcess $ver.BFFPort $script:bffPid
        if ($bffManaged) {
            $lv.Items[0].SubItems[3].Text = [char]0x25CF + " RUNNING"
            $lv.Items[0].ForeColor = $colGreen
            $lv.Items[0].SubItems[4].Text = "Managed"
            $lv.Items[0].BackColor = $colNormalBg
        } else {
            $lv.Items[0].SubItems[3].Text = [char]0x25CF + " RUNNING"
            $lv.Items[0].ForeColor = $colCyan
            $lv.Items[0].SubItems[4].Text = "External"
            $lv.Items[0].BackColor = $colExternalBg
        }
        $btnStartBff.Visible = $false; $btnStopBff.Visible = $true
    } else {
        $lv.Items[0].SubItems[3].Text = [char]0x25CF + " STOPPED"
        $lv.Items[0].ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $lv.Items[0].SubItems[4].Text = ""
        $lv.Items[0].BackColor = $colNormalBg
        $btnStartBff.Visible = $true; $btnStopBff.Visible = $false
    }

    # UI (index 1)
    $uiAlive = Test-PortOpen $ver.UIPort
    if ($uiAlive) {
        $uiManaged = Test-ManagedProcess $ver.UIPort $script:uiPid
        if ($uiManaged) {
            $lv.Items[1].SubItems[3].Text = [char]0x25CF + " RUNNING"
            $lv.Items[1].ForeColor = $colGreen
            $lv.Items[1].SubItems[4].Text = "Managed"
            $lv.Items[1].BackColor = $colNormalBg
        } else {
            $lv.Items[1].SubItems[3].Text = [char]0x25CF + " RUNNING"
            $lv.Items[1].ForeColor = $colCyan
            $lv.Items[1].SubItems[4].Text = "External"
            $lv.Items[1].BackColor = $colExternalBg
        }
        $btnStartUi.Visible = $false; $btnStopUi.Visible = $true
    } else {
        $lv.Items[1].SubItems[3].Text = [char]0x25CF + " STOPPED"
        $lv.Items[1].ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $lv.Items[1].SubItems[4].Text = ""
        $lv.Items[1].BackColor = $colNormalBg
        $btnStartUi.Visible = $true; $btnStopUi.Visible = $false
    }
}

# ══════════════════════════════════════════════
# ── LOGIC ──
# ══════════════════════════════════════════════
function Start-BFF {
    if (Test-PortOpen $ver.BFFPort) {
        $managed = Test-ManagedProcess $ver.BFFPort $script:bffPid
        if ($managed) { Add-Log "BFF already running (Managed). Skipping." }
        else { Add-Log "WARNING: Port $($ver.BFFPort) in use by EXTERNAL process. Skipping BFF." }
        Update-ComponentStatus; return
    }
    $dir = $ver.BFF
    if (-not (Test-Path $dir)) { Add-Log "ERROR: BFF dir not found: $dir"; return }
    Add-Log "Starting BFF..."
    $lv.Items[0].SubItems[3].Text = [char]0x25CF + " STARTING"
    $lv.Items[0].ForeColor = $colAmber
    $lv.Items[0].SubItems[4].Text = "Launching..."
    $form.Refresh()
    $p = Start-Process -FilePath "cmd.exe" -ArgumentList "/k title [$($ver.Label)] BFF && cd /d `"$dir`" && npm start" -PassThru
    $script:bffPid = $p.Id
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 60) {
        if (Test-PortOpen $ver.BFFPort) {
            $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 1)
            Add-Log "BFF is ready on port $($ver.BFFPort). (${elapsed}s)"
            $lv.Items[0].SubItems[4].Text = "Started in ${elapsed}s"
            Update-ComponentStatus; return
        }
        $lv.Items[0].SubItems[4].Text = "Waiting... $([int]$sw.Elapsed.TotalSeconds)s"
        $form.Refresh(); [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Seconds 2
    }
    Add-Log "WARNING: BFF did not become ready within 60s."
    $lv.Items[0].SubItems[3].Text = [char]0x25CF + " TIMEOUT"
    $lv.Items[0].ForeColor = $colAmber
    $lv.Items[0].SubItems[4].Text = "Port not responding"
}

function Stop-BFF {
    if (-not $script:bffPid -and -not (Test-PortOpen $ver.BFFPort)) { Add-Log "BFF not running."; return }
    Add-Log "Stopping BFF..."
    Stop-ManagedProcess $ver.BFFPort $script:bffPid
    $script:bffPid = $null; Update-ComponentStatus; Add-Log "BFF stopped."
}

function Start-UI {
    if (Test-PortOpen $ver.UIPort) {
        $managed = Test-ManagedProcess $ver.UIPort $script:uiPid
        if ($managed) { Add-Log "Frontend UI already running (Managed). Skipping." }
        else { Add-Log "WARNING: Port $($ver.UIPort) in use by EXTERNAL process. Skipping UI." }
        Update-ComponentStatus; return
    }
    $dir = $ver.UI
    if (-not (Test-Path $dir)) { Add-Log "ERROR: UI dir not found: $dir"; return }
    Add-Log "Starting Frontend UI..."
    $lv.Items[1].SubItems[3].Text = [char]0x25CF + " STARTING"
    $lv.Items[1].ForeColor = $colAmber
    $lv.Items[1].SubItems[4].Text = "Launching..."
    $form.Refresh()
    $p = Start-Process -FilePath "cmd.exe" -ArgumentList "/k title [$($ver.Label)] Frontend UI && cd /d `"$dir`" && npm start" -PassThru
    $script:uiPid = $p.Id
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 60) {
        if (Test-PortOpen $ver.UIPort) {
            $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 1)
            Add-Log "Frontend UI is ready on port $($ver.UIPort). (${elapsed}s)"
            $lv.Items[1].SubItems[4].Text = "Started in ${elapsed}s"
            Update-ComponentStatus; return
        }
        $lv.Items[1].SubItems[4].Text = "Waiting... $([int]$sw.Elapsed.TotalSeconds)s"
        $form.Refresh(); [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Seconds 2
    }
    Add-Log "WARNING: Frontend UI did not become ready within 60s."
    $lv.Items[1].SubItems[3].Text = [char]0x25CF + " TIMEOUT"
    $lv.Items[1].ForeColor = $colAmber
    $lv.Items[1].SubItems[4].Text = "Port not responding"
}

function Stop-UI {
    if (-not $script:uiPid -and -not (Test-PortOpen $ver.UIPort)) { Add-Log "Frontend UI not running."; return }
    Add-Log "Stopping Frontend UI..."
    Stop-ManagedProcess $ver.UIPort $script:uiPid
    $script:uiPid = $null; Update-ComponentStatus; Add-Log "Frontend UI stopped."
}

# ── Per-row Stop: kills anything on port (managed or external) ──
# ── Start Both: launch BFF and UI in parallel, poll both ports concurrently ──
function Start-Both {
    # --- Launch BFF process (skip if port already in use) ---
    $launchBff = $false
    if (Test-PortOpen $ver.BFFPort) {
        $managed = Test-ManagedProcess $ver.BFFPort $script:bffPid
        if ($managed) { Add-Log "BFF already running (Managed). Skipping." }
        else { Add-Log "WARNING: Port $($ver.BFFPort) in use by EXTERNAL process. Skipping BFF." }
    } else {
        $dir = $ver.BFF
        if (-not (Test-Path $dir)) { Add-Log "ERROR: BFF dir not found: $dir" }
        else {
            Add-Log "Starting BFF..."
            $lv.Items[0].SubItems[3].Text = [char]0x25CF + " STARTING"
            $lv.Items[0].ForeColor = $colAmber
            $lv.Items[0].SubItems[4].Text = "Launching..."
            $p = Start-Process -FilePath "cmd.exe" -ArgumentList "/k title [$($ver.Label)] BFF && cd /d `"$dir`" && npm start" -PassThru
            $script:bffPid = $p.Id
            $launchBff = $true
        }
    }

    # --- Launch UI process (skip if port already in use) ---
    $launchUi = $false
    if (Test-PortOpen $ver.UIPort) {
        $managed = Test-ManagedProcess $ver.UIPort $script:uiPid
        if ($managed) { Add-Log "Frontend UI already running (Managed). Skipping." }
        else { Add-Log "WARNING: Port $($ver.UIPort) in use by EXTERNAL process. Skipping UI." }
    } else {
        $dir = $ver.UI
        if (-not (Test-Path $dir)) { Add-Log "ERROR: UI dir not found: $dir" }
        else {
            Add-Log "Starting Frontend UI..."
            $lv.Items[1].SubItems[3].Text = [char]0x25CF + " STARTING"
            $lv.Items[1].ForeColor = $colAmber
            $lv.Items[1].SubItems[4].Text = "Launching..."
            $p = Start-Process -FilePath "cmd.exe" -ArgumentList "/k title [$($ver.Label)] Frontend UI && cd /d `"$dir`" && npm start" -PassThru
            $script:uiPid = $p.Id
            $launchUi = $true
        }
    }

    $form.Refresh()

    # --- Poll both ports concurrently ---
    if ($launchBff -or $launchUi) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $bffReady = -not $launchBff
        $uiReady  = -not $launchUi
        while ($sw.Elapsed.TotalSeconds -lt 60 -and (-not $bffReady -or -not $uiReady)) {
            if (-not $bffReady -and (Test-PortOpen $ver.BFFPort)) {
                $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 1)
                Add-Log "BFF is ready on port $($ver.BFFPort). (${elapsed}s)"
                $lv.Items[0].SubItems[4].Text = "Started in ${elapsed}s"
                $bffReady = $true
            }
            if (-not $uiReady -and (Test-PortOpen $ver.UIPort)) {
                $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 1)
                Add-Log "Frontend UI is ready on port $($ver.UIPort). (${elapsed}s)"
                $lv.Items[1].SubItems[4].Text = "Started in ${elapsed}s"
                $uiReady = $true
            }
            if (-not $bffReady) { $lv.Items[0].SubItems[4].Text = "Waiting... $([int]$sw.Elapsed.TotalSeconds)s" }
            if (-not $uiReady)  { $lv.Items[1].SubItems[4].Text = "Waiting... $([int]$sw.Elapsed.TotalSeconds)s" }
            $form.Refresh(); [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Seconds 2
        }
        if (-not $bffReady) {
            Add-Log "WARNING: BFF did not become ready within 60s."
            $lv.Items[0].SubItems[3].Text = [char]0x25CF + " TIMEOUT"
            $lv.Items[0].ForeColor = $colAmber
            $lv.Items[0].SubItems[4].Text = "Port not responding"
        }
        if (-not $uiReady) {
            Add-Log "WARNING: Frontend UI did not become ready within 60s."
            $lv.Items[1].SubItems[3].Text = [char]0x25CF + " TIMEOUT"
            $lv.Items[1].ForeColor = $colAmber
            $lv.Items[1].SubItems[4].Text = "Port not responding"
        }
    }
    Update-ComponentStatus
}

$btnStartBff.Add_Click({ Start-BFF })
$btnStopBff.Add_Click({
    Add-Log "Stopping BFF (force)..."
    if ($script:bffPid) { Stop-ManagedProcess $ver.BFFPort $script:bffPid; $script:bffPid = $null }
    Stop-AnyOnPort $ver.BFFPort
    $lv.Items[0].SubItems[3].Text = [char]0x25CF + " STOPPED"
    $lv.Items[0].ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
    $lv.Items[0].SubItems[4].Text = ""
    $lv.Items[0].BackColor = $colNormalBg
    $btnStartBff.Visible = $true; $btnStopBff.Visible = $false
    $form.Refresh()
    Add-Log "BFF stopped."
})
$btnStartUi.Add_Click({ Start-UI })
$btnStopUi.Add_Click({
    Add-Log "Stopping Frontend UI (force)..."
    if ($script:uiPid) { Stop-ManagedProcess $ver.UIPort $script:uiPid; $script:uiPid = $null }
    Stop-AnyOnPort $ver.UIPort
    $lv.Items[1].SubItems[3].Text = [char]0x25CF + " STOPPED"
    $lv.Items[1].ForeColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
    $lv.Items[1].SubItems[4].Text = ""
    $lv.Items[1].BackColor = $colNormalBg
    $btnStartUi.Visible = $true; $btnStopUi.Visible = $false
    $form.Refresh()
    Add-Log "Frontend UI stopped."
})

# ── Start/Stop/Restart All: skip external processes ──
$btnStartAll.Add_Click({ Start-Both })
$btnStopAll.Add_Click({
    # Stop UI first, then BFF — skip external
    if ((Test-PortOpen $ver.UIPort) -and -not $script:uiPid -and -not (Test-ManagedProcess $ver.UIPort $script:uiPid)) {
        Add-Log "Skipping Frontend UI (external on port $($ver.UIPort))."
    } else { Stop-UI }
    if ((Test-PortOpen $ver.BFFPort) -and -not $script:bffPid -and -not (Test-ManagedProcess $ver.BFFPort $script:bffPid)) {
        Add-Log "Skipping BFF (external on port $($ver.BFFPort))."
    } else { Stop-BFF }
    Add-Log "All managed components stopped."
})
$btnRestartAll.Add_Click({
    Add-Log "Restarting all managed components..."
    if ($script:uiPid -or (Test-ManagedProcess $ver.UIPort $script:uiPid)) { Stop-UI }
    if ($script:bffPid -or (Test-ManagedProcess $ver.BFFPort $script:bffPid)) { Stop-BFF }
    Start-Sleep -Seconds 1
    Start-Both; Add-Log "Restart complete."
})
$btnRefresh.Add_Click({
    Add-Log "Refreshing status..."; Update-ComponentStatus; Add-Log "Status refreshed."
})

# ── Auto-Monitor Timer ──
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 30000
$timer.Add_Tick({
    $bffAlive = Test-PortOpen $ver.BFFPort
    if (-not $bffAlive -and $script:bffPid) {
        Add-Log "BFF is DOWN! Restarting..."; $script:bffPid = $null; Start-BFF
    }
    $uiAlive = Test-PortOpen $ver.UIPort
    if (-not $uiAlive -and $script:uiPid) {
        Add-Log "Frontend UI is DOWN! Restarting..."; $script:uiPid = $null; Start-UI
    }
    Update-ComponentStatus
})

$btnMonitor.Add_Click({
    $script:monitorEnabled = -not $script:monitorEnabled
    if ($script:monitorEnabled) {
        $timer.Start()
        $btnMonitor.Text = "  Auto-Monitor ON"
        $btnMonitor.BackColor = $accent
        $btnMonitor.ForeColor = [System.Drawing.Color]::White
        Add-Log "Auto-monitor enabled (every 30s)."
    } else {
        $timer.Stop()
        $btnMonitor.Text = "  Auto-Monitor OFF"
        $btnMonitor.BackColor = $colCard
        $btnMonitor.ForeColor = $accent
        Add-Log "Auto-monitor disabled."
    }
})

# ── Initial status check ──
Update-ComponentStatus
Add-Log "$($ver.Label) Frontend & BFF Launcher ready."

# ── Cleanup on close ──
$form.Add_FormClosing({
    $timer.Stop()
    if ($script:uiPid) { Stop-ManagedProcess $ver.UIPort $script:uiPid; $script:uiPid = $null }
    if ($script:bffPid) { Stop-ManagedProcess $ver.BFFPort $script:bffPid; $script:bffPid = $null }
})

[System.Windows.Forms.Application]::Run($form)
