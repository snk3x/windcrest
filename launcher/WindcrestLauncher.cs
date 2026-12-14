// Windcrest FFXI launcher: one-click launch of Ashita + xiloader for the private server.
// Build: csc /target:winexe /win32manifest:app.manifest /win32icon:icon.ico /out:..\WindcrestLauncher.exe WindcrestLauncher.cs
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static class Program
{
    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (s, e) => { };   // never let a cosmetic UI error kill a download
        Application.Run(new LauncherForm());
    }
}

class Cfg
{
    public string ServerName = "Windcrest";
    public string Subtitle = "FINAL FANTASY XI  -  private server";
    public string ServerHost = "100.127.122.101";
    public int LoginPort = 54231;   // xiloader TLS login (not probed: a bare connect makes the server log handshake errors)
    public int StatusPort = 54002;  // search server: plain TCP, a bare connect logs nothing
    public int Width = 1920, Height = 1080;
    public int BgRes = 2048;        // FFXI background resolution (4096 can give a black screen on laptop GPUs)

    public static Cfg Load(string path)
    {
        var c = new Cfg();
        if (!File.Exists(path)) return c;
        foreach (var raw in File.ReadAllLines(path))
        {
            var line = raw.Trim();
            if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(";")) continue;
            int i = line.IndexOf('=');
            if (i < 0) continue;
            string k = line.Substring(0, i).Trim().ToLowerInvariant(), v = line.Substring(i + 1).Trim();
            int n;
            switch (k)
            {
                case "servername": c.ServerName = v; break;
                case "subtitle": c.Subtitle = v; break;
                case "serverhost": c.ServerHost = v; break;
                case "loginport": if (int.TryParse(v, out n)) c.LoginPort = n; break;
                case "width": if (int.TryParse(v, out n)) c.Width = n; break;
                case "height": if (int.TryParse(v, out n)) c.Height = n; break;
                case "statusport": if (int.TryParse(v, out n)) c.StatusPort = n; break;
                case "bgres": if (int.TryParse(v, out n) && n >= 512) c.BgRes = n; break;
            }
        }
        return c;
    }
}

class FlatButton : Button
{
    public Color Accent = Color.FromArgb(214, 170, 92);
    public bool Primary;
    public FlatButton()
    {
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 1;
        Cursor = Cursors.Hand;
        ForeColor = Color.White;
        BackColor = Color.FromArgb(40, 44, 58);
        FlatAppearance.BorderColor = Color.FromArgb(90, 96, 120);
        FlatAppearance.MouseOverBackColor = Color.FromArgb(60, 66, 86);
        Font = new Font("Segoe UI", 10f);
    }
    public void MakePrimary()
    {
        Primary = true;
        BackColor = Color.FromArgb(176, 128, 52);
        FlatAppearance.BorderColor = Accent;
        FlatAppearance.MouseOverBackColor = Color.FromArgb(206, 152, 66);
        Font = new Font("Segoe UI Semibold", 18f);
    }
}

class LauncherForm : Form
{
    readonly string Root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
    readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "WindcrestLauncher");
    Cfg cfg;
    Image bg;
    TextBox user, pass;
    CheckBox remember, enhanced;
    Label tsLabel, srvLabel, msg;
    FlatButton play, install;
    ProgressBar bar;
    bool tsOk, srvOk, bundled, installing;
    string ffxiDir, polDir;
    System.Windows.Forms.Timer poll;
    bool warnedXi;

    public LauncherForm()
    {
        cfg = Cfg.Load(Path.Combine(Root, "launcher.ini"));
        Text = cfg.ServerName + " - FFXI Launcher";
        ClientSize = new Size(900, 540);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(18, 20, 28);
        DoubleBuffered = true;
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        string bgPath = Path.Combine(Root, "launcher", "background.png");
        if (File.Exists(bgPath)) try { bg = Image.FromFile(bgPath); } catch { }

        var panel = new Panel { BackColor = Color.FromArgb(200, 16, 18, 26), Bounds = new Rectangle(540, 150, 330, 360) };
        Controls.Add(panel);

        panel.Controls.Add(MkLabel("Username", 20, 16));
        user = MkBox(20, 38, false); panel.Controls.Add(user);
        panel.Controls.Add(MkLabel("Password", 20, 80));
        pass = MkBox(20, 102, true); panel.Controls.Add(pass);
        remember = new CheckBox { Text = "Remember me", ForeColor = Color.Gainsboro, Location = new Point(20, 140), AutoSize = true, Font = new Font("Segoe UI", 9f), BackColor = Color.Transparent };
        panel.Controls.Add(remember);
        enhanced = new CheckBox { Text = "Enhanced UI", ForeColor = Color.Gainsboro, Location = new Point(170, 140), AutoSize = true, Font = new Font("Segoe UI", 9f), BackColor = Color.Transparent };
        new ToolTip().SetToolTip(enhanced, "Off: the plain FFXI interface.\nOn: XIUI bars and party list, the Quest Guide, distance/timestamp add-ons,\nbrighter lighting, F11 lighting / F12 FPS and Ctrl/Alt+F1-F6 alliance targeting.");
        enhanced.CheckedChanged += (s, e) => SaveEnhanced();
        panel.Controls.Add(enhanced);

        play = new FlatButton { Text = "PLAY", Bounds = new Rectangle(20, 172, 290, 64) };
        play.MakePrimary();
        play.Click += (s, e) => Play();
        panel.Controls.Add(play);
        install = new FlatButton { Text = "INSTALL FFXI", Bounds = new Rectangle(20, 172, 290, 64), Visible = false };
        install.MakePrimary();
        install.Font = new Font("Segoe UI Semibold", 15f);
        install.Click += (s, e) => InstallGame();
        panel.Controls.Add(install);
        bar = new ProgressBar { Bounds = new Rectangle(30, 425, 490, 12), Visible = false, Minimum = 0, Maximum = 1000 };
        Controls.Add(bar);

        var create = new FlatButton { Text = "Create account", Bounds = new Rectangle(20, 248, 140, 34) };
        create.Click += (s, e) => CreateAccount();
        panel.Controls.Add(create);
        var update = new FlatButton { Text = "Update game", Bounds = new Rectangle(170, 248, 140, 34) };
        update.Click += (s, e) => UpdateGame();
        panel.Controls.Add(update);

        tsLabel = MkLabel("", 20, 296); panel.Controls.Add(tsLabel);
        srvLabel = MkLabel("", 20, 318); panel.Controls.Add(srvLabel);

        msg = new Label { ForeColor = Color.FromArgb(255, 210, 140), BackColor = Color.Transparent, Font = new Font("Segoe UI", 9.5f), Bounds = new Rectangle(30, 470, 490, 50) };
        Controls.Add(msg);

        var folder = new LinkLabel { Text = "Open game folder", LinkColor = Color.Silver, ActiveLinkColor = Color.White, BackColor = Color.Transparent, Location = new Point(30, 445), AutoSize = true };
        folder.Click += (s, e) => Process.Start("explorer.exe", "\"" + Root + "\"");
        Controls.Add(folder);

        LoadSaved();
        ResolveGame();
        AcceptButton = play;
        Shown += (s, e) => { if (user.Text.Length == 0) user.Focus(); else pass.Focus(); RefreshStatus(); };
        poll = new System.Windows.Forms.Timer { Interval = 30000 };
        poll.Tick += (s, e) => RefreshStatus();
        poll.Start();
    }

    Label MkLabel(string t, int x, int y)
    {
        return new Label { Text = t, ForeColor = Color.Gainsboro, BackColor = Color.Transparent, Location = new Point(x, y), AutoSize = true, Font = new Font("Segoe UI", 9.5f) };
    }

    TextBox MkBox(int x, int y, bool pw)
    {
        return new TextBox { Location = new Point(x, y), Width = 290, Font = new Font("Segoe UI", 11f), BackColor = Color.FromArgb(34, 38, 50), ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle, UseSystemPasswordChar = pw };
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        if (bg != null) g.DrawImage(bg, ClientRectangle);
        else
        {
            using (var b = new LinearGradientBrush(ClientRectangle, Color.FromArgb(28, 34, 58), Color.FromArgb(12, 12, 18), 60f)) g.FillRectangle(b, ClientRectangle);
            using (var glow = new GraphicsPath())
            {
                glow.AddEllipse(-200, 260, 900, 520);
                using (var pb = new PathGradientBrush(glow) { CenterColor = Color.FromArgb(70, 214, 170, 92), SurroundColors = new[] { Color.FromArgb(0, 0, 0, 0) } })
                    g.FillPath(pb, glow);
            }
            var rnd = new Random(11);
            for (int i = 0; i < 90; i++)
            {
                int a = rnd.Next(40, 160), x = rnd.Next(0, 900), y = rnd.Next(0, 300), r = rnd.Next(1, 3);
                using (var sb = new SolidBrush(Color.FromArgb(a, 255, 255, 255))) g.FillEllipse(sb, x, y, r, r);
            }
        }
        using (var shade = new SolidBrush(Color.FromArgb(bg != null ? 90 : 0, 0, 0, 0))) g.FillRectangle(shade, 0, 0, 900, 140);
        using (var f = new Font("Georgia", 42f, FontStyle.Bold))
        using (var gold = new LinearGradientBrush(new Rectangle(30, 40, 500, 70), Color.FromArgb(255, 236, 196), Color.FromArgb(206, 150, 64), 90f))
        {
            g.DrawString(cfg.ServerName.ToUpperInvariant(), f, Brushes.Black, 33, 43);
            g.DrawString(cfg.ServerName.ToUpperInvariant(), f, gold, 30, 40);
        }
        using (var f2 = new Font("Segoe UI", 12f)) g.DrawString(cfg.Subtitle, f2, Brushes.Gainsboro, 36, 112);
        using (var pen = new Pen(Color.FromArgb(150, 214, 170, 92), 1f)) g.DrawLine(pen, 36, 142, 420, 142);
    }

    // ---------- status ----------
    void RefreshStatus()
    {
        ThreadPool.QueueUserWorkItem(_ =>
        {
            bool ts = TailscaleUp();
            bool srv = PortOpen(cfg.ServerHost, cfg.StatusPort, 2500);
            try
            {
                BeginInvoke((Action)(() =>
                {
                    tsOk = ts; srvOk = srv;
                    tsLabel.Text = (ts ? "\u25CF  " : "\u25CB  ") + "Tailscale " + (ts ? "connected" : "not connected");
                    tsLabel.ForeColor = ts ? Color.FromArgb(120, 220, 140) : Color.FromArgb(240, 120, 110);
                    srvLabel.Text = (srv ? "\u25CF  " : "\u25CB  ") + "Server " + (srv ? "online" : "unreachable");
                    srvLabel.ForeColor = srv ? Color.FromArgb(120, 220, 140) : Color.FromArgb(240, 120, 110);
                }));
            }
            catch { }
        });
    }

    static bool PortOpen(string host, int port, int ms)
    {
        try
        {
            using (var c = new TcpClient())
            {
                var r = c.BeginConnect(host, port, null, null);
                bool ok = r.AsyncWaitHandle.WaitOne(ms) && c.Connected;
                try { c.EndConnect(r); } catch { }
                return ok;
            }
        }
        catch { return false; }
    }

    static bool TailscaleUp()
    {
        foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
            foreach (var a in ni.GetIPProperties().UnicastAddresses)
            {
                var b = a.Address.GetAddressBytes();
                if (b.Length == 4 && b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true; // 100.64.0.0/10
            }
        }
        return false;
    }

    // ---------- first-run setup (registry + COM registration) ----------
    void ResolveGame()
    {
        string bf = Path.Combine(Root, "FINAL FANTASY XI"), bp = Path.Combine(Root, "PlayOnlineViewer");
        if (File.Exists(Path.Combine(bf, "FFXiMain.dll")) && Directory.Exists(bp))
        { bundled = true; ffxiDir = bf; polDir = bp; }
        else
        {
            bundled = false; ffxiDir = null; polDir = null;
            try
            {
                using (var k = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32))
                using (var f = k.OpenSubKey(@"SOFTWARE\PlayOnlineUS\InstallFolder"))
                {
                    if (f != null)
                    {
                        var a = (f.GetValue("0001") as string ?? "").TrimEnd('\\');
                        var b = (f.GetValue("1000") as string ?? "").TrimEnd('\\');
                        if (a.Length > 0 && File.Exists(Path.Combine(a, "FFXiMain.dll"))) { ffxiDir = a; polDir = b; }
                    }
                }
            }
            catch { }
        }
        bool have = ffxiDir != null;
        play.Visible = have; install.Visible = !have && !installing;
        if (!have && !installing) msg.Text = "FINAL FANTASY XI isn't installed yet. Click INSTALL FFXI: it downloads the official installer from Square Enix (about 7.7 GB).";
    }

    void EnsureSetup()
    {
        if (ffxiDir == null) throw new Exception("FINAL FANTASY XI isn't installed yet.");
        ApplyPolPatches();
        EnsureFfxiDefaults();
        if (!bundled) return;   // a real install already registered itself
        string ffxi = ffxiDir, pol = polDir;

        using (var k = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32))
        {
            using (var p = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS"))
                if (p.GetValue("CommonFilesFolder") == null) p.SetValue("CommonFilesFolder", @"C:\Program Files (x86)\Common Files\");
            string marker = null;
            using (var f = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\InstallFolder"))
            {
                marker = f.GetValue("1000") as string;
                f.SetValue("0001", ffxi + "\\");
                f.SetValue("1000", pol);
            }
            using (var i = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\Interface"))
            {
                if (i.GetValue("1000") == null) i.SetValue("1000", "001b1394");
                if (i.GetValue("0001") == null) i.SetValue("0001", "0");
            }
            using (var v = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\SquareEnix\PlayOnlineViewer"))
                v.SetValue("FirstBootPlayMovie", 0, RegistryValueKind.DWord);
            using (var s = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\SquareEnix\PlayOnlineViewer\Settings"))
            {
                if (s.GetValue("Language") == null) s.SetValue("Language", 1, RegistryValueKind.DWord);
                if (s.GetValue("SupportLanguage") == null) s.SetValue("SupportLanguage", 1, RegistryValueKind.DWord);
                s.SetValue("ResetSettings", 0, RegistryValueKind.DWord);
            }
            using (var x = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\SquareEnix\FinalFantasyXI"))
                x.SetValue("bFirst", "0");

            // xiloader creates the POL/FFXI COM objects, so they must be registered to THIS folder's DLLs.
            // Check the actual CLSIDs (a marker file can't tell if an uninstall or a moved folder broke them).
            var com = new[] {
                new[] { "{3501F5DD-7894-42df-866A-A2B6527D8049}", Path.Combine(pol, @"viewer\com\polcore.dll") },
                new[] { "{40555AAE-53AD-4ABC-AE65-8441755E7D69}", Path.Combine(pol, @"viewer\com\app.dll") },
                new[] { "{989D790D-6236-11D4-80E9-00105A81E890}", Path.Combine(ffxi, "FFXi.dll") },
                new[] { "{0DF0E951-D03C-4A94-90EF-40AE60668F5F}", Path.Combine(ffxi, "FFXi.dll") },
                new[] { "{1027DC46-750D-4B1F-8834-1D25B8BEBAB8}", Path.Combine(ffxi, "FFXiMain.dll") } };
            bool comOk = true;
            foreach (var c in com) if (!ComPointsTo(c[0], c[1])) { comOk = false; break; }
            if (!comOk)
            {
                string regsvr = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"SysWOW64\regsvr32.exe");
                foreach (var dll in new[] { Path.Combine(pol, @"viewer\com\polcore.dll"), Path.Combine(pol, @"viewer\com\app.dll"), Path.Combine(ffxi, "FFXi.dll"), Path.Combine(ffxi, "FFXiMain.dll"), Path.Combine(ffxi, "FFXiVersions.dll") })
                {
                    if (!File.Exists(dll)) continue;
                    var pr = Process.Start(new ProcessStartInfo(regsvr, "/s \"" + dll + "\"") { UseShellExecute = false, CreateNoWindow = true });
                    pr.WaitForExit(20000);
                }
                Directory.CreateDirectory(DataDir);
                File.WriteAllText(Path.Combine(DataDir, "registered.txt"), pol);
            }
        }
        // PlayOnline writes temp files to <viewer>\..\..\data\win
        try { Directory.CreateDirectory(Path.GetFullPath(Path.Combine(Root, @"..\data\win"))); } catch { }
    }

    // Game window size, clamped to the primary screen so a 1080p laptop isn't given a window bigger than its display.
    int GameW { get { return Math.Min(cfg.Width, Screen.PrimaryScreen.Bounds.Width); } }
    int GameH { get { return Math.Min(cfg.Height, Screen.PrimaryScreen.Bounds.Height); } }

    // A fresh install (or a copied game folder) has no display settings in the registry, and FFXI can come up
    // as a black screen. Fill in any missing value; values the player already set are left alone.
    void EnsureFfxiDefaults()
    {
        var d = new Dictionary<string, int> {
            { "0000", 6 }, { "0001", GameW }, { "0002", GameH }, { "0003", cfg.BgRes }, { "0004", cfg.BgRes },
            { "0007", 1 }, { "0011", 2 }, { "0017", 0 }, { "0018", 2 }, { "0019", 1 }, { "0020", 0 }, { "0021", 1 },
            { "0022", 0 }, { "0023", 0 }, { "0028", 0 }, { "0029", 20 }, { "0030", 0 }, { "0034", 1 }, { "0035", 1 },
            { "0036", 2 }, { "0037", GameW }, { "0038", GameH }, { "0039", 1 }, { "0040", 0 }, { "0041", 0 },
            { "0043", 1 }, { "0044", 1 }, { "0045", 0 } };
        try
        {
            using (var k = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32))
            using (var x = k.CreateSubKey(@"SOFTWARE\PlayOnlineUS\SquareEnix\FinalFantasyXI"))
            {
                foreach (var kv in d)
                    if (x.GetValue(kv.Key) == null) x.SetValue(kv.Key, kv.Value, RegistryValueKind.DWord);
                if (x.GetValue("bFirst") == null) x.SetValue("bFirst", "0");
            }
        }
        catch { }
    }

    static bool XiloaderRunning()
    {
        foreach (var p in Process.GetProcessesByName("xiloader")) { p.Dispose(); return true; }
        return false;
    }

    // The shipped XIUI layout is made for 1920x1080. On a smaller game window, a saved position that would land
    // off screen is moved to keep the same distance from the right/bottom edge (XIUI applies saved positions on load).
    // Shipped 1920-wide x positions: centred windows {x, width}, and windows kept clear of the native command menu on the right.
    static readonly Dictionary<string, int[]> CentredX = new Dictionary<string, int[]> {
        { "ExpBar", new[] { 685, 550 } }, { "PlayerBar", new[] { 696, 528 } }, { "CastBar", new[] { 710, 500 } } };
    static readonly Dictionary<string, int> RightX = new Dictionary<string, int> {
        { "PartyList", 1400 }, { "EnemyList", 1400 }, { "CastCost", 1480 }, { "GilTracker", 1610 }, { "InventoryTracker", 1700 } };

    void FitXiuiLayout()
    {
        try
        {
            string p = Path.Combine(Root, @"Ashita\config\addons\xiui\profiles\Default.lua");
            if (!File.Exists(p)) return;
            string text = File.ReadAllText(p);
            int w = GameW, h = GameH;
            var re = new System.Text.RegularExpressions.Regex(@"(\[""windowPositions""\]\[""([A-Za-z]+)""\]\[""([xy])""\] = )(-?\d+);");
            string outp = re.Replace(text, m =>
            {
                int v = int.Parse(m.Groups[4].Value);
                bool isX = m.Groups[3].Value == "x";
                int size = isX ? w : h, refSize = isX ? 1920 : 1080, margin = isX ? 100 : 60;
                string name = m.Groups[2].Value;
                int rx;
                if (isX && size < refSize && CentredX.ContainsKey(name) && v == CentredX[name][0])
                    v = Math.Max(0, (size - CentredX[name][1]) / 2);                 // shipped centred window: re-centre
                else if (isX && size < refSize && RightX.TryGetValue(name, out rx) && v == rx)
                    v = Math.Max(0, size - (refSize - v));                           // shipped right-side window: same gap to the right edge
                else if (size < refSize && v > size - margin)
                    v = Math.Max(0, size - (refSize - v));                           // anything else that would be off screen
                return m.Groups[1].Value + v + ";";
            });
            if (outp != text) File.WriteAllText(p, outp);
        }
        catch { }
    }

    static bool ComPointsTo(string clsid, string file)
    {
        try
        {
            using (var k = RegistryKey.OpenBaseKey(RegistryHive.ClassesRoot, RegistryView.Registry32))
            using (var s = k.OpenSubKey(@"CLSID\" + clsid + @"\InprocServer32"))
            {
                var v = s == null ? null : s.GetValue("") as string;
                if (string.IsNullOrEmpty(v)) return false;
                v = Environment.ExpandEnvironmentVariables(v.Trim('"'));
                return string.Equals(Path.GetFullPath(v), Path.GetFullPath(file), StringComparison.OrdinalIgnoreCase);
            }
        }
        catch { return false; }
    }

    void WriteBootIni(string jsonPath)
    {
        string tpl = Path.Combine(Root, @"Ashita\config\boot\windcrest.template.ini");
        string outp = Path.Combine(Root, @"Ashita\config\boot\windcrest.ini");
        string text = File.ReadAllText(tpl);
        text = text.Replace("{XILOADER}", Path.Combine(Root, @"xiloader\xiloader.exe").Replace("\\", "\\\\"))
                   .Replace("{FFXIDIR}", ffxiDir)
                   .Replace("{SERVER}", cfg.ServerHost)
                   .Replace("{JSON}", jsonPath)
                   .Replace("{WIDTH}", GameW.ToString())
                   .Replace("{HEIGHT}", GameH.ToString())
                   .Replace("{BGRES}", cfg.BgRes.ToString())
                   .Replace("{SCRIPT}", StartupScript());
        File.WriteAllText(outp, text);
    }

    static string Js(string s)
    {
        var sb = new StringBuilder("\"");
        foreach (char c in s)
        {
            if (c == '"' || c == '\\') sb.Append('\\').Append(c);
            else if (c < 32) sb.AppendFormat("\\u{0:x4}", (int)c);
            else sb.Append(c);
        }
        return sb.Append('"').ToString();
    }

    void Play()
    {
        if (user.Text.Trim().Length == 0 || pass.Text.Length == 0) { msg.Text = "Enter your username and password. No account yet? Click \"Create account\"."; return; }
        if (!tsOk) { msg.Text = "Tailscale isn't connected. Open Tailscale and sign in, then try again."; RefreshStatus(); return; }
        if (!srvOk) { msg.Text = "The server isn't answering right now. It may be restarting; try again in a minute."; RefreshStatus(); return; }
        if (!warnedXi && XiloaderRunning())
        {
            warnedXi = true;
            msg.Text = "FFXI (xiloader) is already running. If that's a stuck old window, close it in Task Manager first. Press PLAY again to start another copy anyway.";
            return;
        }
        warnedXi = false;
        try
        {
            play.Enabled = false; msg.Text = "Starting...";
            EnsureSetup();
            SaveCreds();
            Directory.CreateDirectory(DataDir);
            string json = Path.Combine(DataDir, "login.json");
            File.WriteAllText(json, "{ \"username\": " + Js(user.Text.Trim()) + ", \"password\": " + Js(pass.Text) + " }");
            WriteBootIni(json);
            if (enhanced.Checked) FitXiuiLayout();
            var psi = new ProcessStartInfo(Path.Combine(Root, @"Ashita\Ashita-cli.exe"), "windcrest.ini")
            {
                WorkingDirectory = Path.Combine(Root, "Ashita"),
                UseShellExecute = false,
                CreateNoWindow = true,
            };
            Process.Start(psi);
            // remove the credential file once xiloader has read it
            var t = new System.Windows.Forms.Timer { Interval = 45000 };
            t.Tick += (s, e) => { t.Stop(); try { File.Delete(json); } catch { } play.Enabled = true; msg.Text = ""; };
            t.Start();
            msg.Text = "Launching FFXI... this window can stay open or be closed.";
            WindowState = FormWindowState.Minimized;
        }
        catch (Exception ex)
        {
            play.Enabled = true;
            msg.Text = "Couldn't start: " + ex.Message;
        }
    }

    void CreateAccount()
    {
        if (!srvOk) { msg.Text = "The server must be online (and Tailscale connected) to create an account."; return; }
        try
        {
            EnsureSetup();
            Process.Start(new ProcessStartInfo(Path.Combine(Root, @"xiloader\xiloader.exe"), "--server " + cfg.ServerHost) { UseShellExecute = true, WorkingDirectory = Path.Combine(Root, "xiloader") });
            msg.Text = "In the window that opened choose \"Create new account\", then come back and press Play.";
        }
        catch (Exception ex) { msg.Text = "Couldn't open account setup: " + ex.Message; }
    }

    void UpdateGame()
    {
        try
        {
            EnsureSetup();
            string pol = Path.Combine(polDir, "pol.exe");
            if (!File.Exists(pol)) { msg.Text = "PlayOnline Viewer (pol.exe) not found."; return; }
            var pr = Process.Start(new ProcessStartInfo(pol) { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(pol) });
            ThreadPool.QueueUserWorkItem(_ =>
            {
                try { pr.WaitForExit(); } catch { }
                Thread.Sleep(2000);
                int n = ApplyPolPatches();
                if (n > 0) Ui(() => msg.Text = "Finished PlayOnline's update (" + n + " file(s)). If it showed an error, click Update game again; otherwise press PLAY.");
            });
            msg.Text = "If PlayOnline says \"Cannot move version update files\", click OK and close it: the launcher finishes that step for you. In PlayOnline open the settings (gear) menu, choose Check Files > FINAL FANTASY XI, and let it update. Then close it and press Play.";
        }
        catch (Exception ex) { msg.Text = "Couldn't open PlayOnline: " + ex.Message; }
    }

    // PlayOnline downloads self-updates into <pol>\patchfiles\PlayOnlineViewer\... and then moves them
    // into place; files it has loaded (polcore.dll) can't be moved, which leaves an old DLL behind and
    // shows "Cannot move version update files". Copy any pending patch file whose destination differs.
    int ApplyPolPatches()
    {
        int copied = 0;
        try
        {
            if (polDir == null) return 0;
            string root = Path.Combine(polDir, @"patchfiles\PlayOnlineViewer");
            if (!Directory.Exists(root)) return 0;
            foreach (var src in Directory.GetFiles(root, "*", SearchOption.AllDirectories))
            {
                string rel = src.Substring(root.Length).TrimStart('\\');
                string dst = Path.Combine(polDir, rel);
                if (File.Exists(dst) && SameFile(src, dst)) continue;
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                File.Copy(src, dst, true);
                copied++;
            }
        }
        catch { }
        return copied;
    }

    static bool SameFile(string a, string b)
    {
        var fa = new FileInfo(a); var fb = new FileInfo(b);
        if (fa.Length != fb.Length) return false;
        using (var h = SHA256.Create())
        using (var sa = File.OpenRead(a)) using (var sb = File.OpenRead(b))
            return Convert.ToBase64String(h.ComputeHash(sa)) == Convert.ToBase64String(h.ComputeHash(sb));
    }

    // ---------- download + run the official Square Enix installer ----------
    static readonly string[] Parts = { "part1.exe", "part2.rar", "part3.rar", "part4.rar", "part5.rar" };
    const string PartBase = "https://gdl.square-enix.com/ffxi/download/us/FFXIFullSetup_US.";

    void InstallGame()
    {
        if (installing) return;
        string dir = Path.Combine(Root, "ffxi-installer");
        try
        {
            var drive = new DriveInfo(Path.GetPathRoot(Root));
            if (drive.AvailableFreeSpace < 26L * 1024 * 1024 * 1024)
            { msg.Text = "Not enough free space on " + drive.Name + " (about 26 GB needed: 8 GB download + 16 GB game)."; return; }
        }
        catch { }
        installing = true; install.Visible = false; bar.Visible = true; bar.Value = 0;
        Directory.CreateDirectory(dir);
        System.Net.ServicePointManager.SecurityProtocol = (System.Net.SecurityProtocolType)3072;
        ThreadPool.QueueUserWorkItem(_ =>
        {
            try
            {
                long total = 0, done = 0;
                var sizes = new long[Parts.Length];
                for (int i = 0; i < Parts.Length; i++)
                {
                    var rq = (System.Net.HttpWebRequest)System.Net.WebRequest.Create(PartBase + Parts[i]);
                    rq.Method = "HEAD";
                    using (var rs = rq.GetResponse()) sizes[i] = rs.ContentLength;
                    total += sizes[i];
                }
                var buf = new byte[1 << 20];
                for (int i = 0; i < Parts.Length; i++)
                {
                    string file = Path.Combine(dir, "FFXIFullSetup_US." + Parts[i]);
                    string part = file + ".partial";
                    if (File.Exists(file) && new FileInfo(file).Length == sizes[i]) { done += sizes[i]; continue; }
                    if (File.Exists(file)) { if (File.Exists(part)) File.Delete(part); File.Move(file, part); }
                    for (int attempt = 0; ; attempt++)
                    {
                        long have = File.Exists(part) ? new FileInfo(part).Length : 0;
                        if (have > sizes[i]) { File.Delete(part); have = 0; }
                        if (have == sizes[i]) break;
                        try
                        {
                            var rq = (System.Net.HttpWebRequest)System.Net.WebRequest.Create(PartBase + Parts[i]);
                            rq.ReadWriteTimeout = 60000; rq.Timeout = 60000;
                            if (have > 0) rq.AddRange(have);
                            using (var rs = (System.Net.HttpWebResponse)rq.GetResponse())
                            {
                                bool append = have > 0 && rs.StatusCode == System.Net.HttpStatusCode.PartialContent;
                                if (!append) have = 0;
                                using (var src = rs.GetResponseStream())
                                using (var dst = new FileStream(part, append ? FileMode.Append : FileMode.Create))
                                {
                                    int n; long got = have; var last = DateTime.MinValue;
                                    while ((n = src.Read(buf, 0, buf.Length)) > 0)
                                    {
                                        dst.Write(buf, 0, n); got += n;
                                        if ((DateTime.Now - last).TotalMilliseconds > 400)
                                        {
                                            last = DateTime.Now;
                                            long d = done + got; int pi = i + 1;
                                            Ui(() =>
                                            {
                                                SetBar(d, total);
                                                msg.Text = string.Format("Downloading FFXI from Square Enix: part {0} of {1}, {2:0.0} of {3:0.0} GB. You can leave this running.", pi, Parts.Length, d / 1073741824.0, total / 1073741824.0);
                                            });
                                        }
                                    }
                                }
                            }
                        }
                        catch (Exception)
                        {
                            if (attempt >= 20) throw;
                            int a2 = attempt + 1;
                            Ui(() => msg.Text = "Connection dropped, retrying (" + a2 + ")...");
                            Thread.Sleep(5000);
                        }
                    }
                    File.Move(part, file);
                    done += sizes[i];
                }
                if (!SignedBySquareEnix(Path.Combine(dir, "FFXIFullSetup_US.part1.exe")))
                    throw new Exception("The downloaded installer isn't signed by Square Enix, so it won't be run. Delete the ffxi-installer folder and try again.");
                Ui(() => { bar.Value = 1000; msg.Text = "Download done. Unpacking: click Install in the window that opens (keep the suggested folder)."; });
                var sfx = Process.Start(new ProcessStartInfo(Path.Combine(dir, "FFXIFullSetup_US.part1.exe")) { UseShellExecute = true, WorkingDirectory = dir });
                sfx.WaitForExit();
                string setup = null;
                foreach (var f in Directory.GetFiles(dir, "FFXISetup.exe", SearchOption.AllDirectories)) { setup = f; break; }
                if (setup == null) throw new Exception("Couldn't find FFXISetup.exe after unpacking. Open the ffxi-installer folder and run it by hand.");
                BeginInvoke((Action)(() => { msg.Text = "Running the FINAL FANTASY XI setup. Accept the defaults and click through to the end."; }));
                var st = Process.Start(new ProcessStartInfo(setup) { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(setup) });
                st.WaitForExit();
                // the setup may hand off to child processes; give it a moment, then look for the install
                for (int t = 0; t < 120 && !GameRegistered(); t++) Thread.Sleep(5000);
                BeginInvoke((Action)(() =>
                {
                    installing = false; bar.Visible = false;
                    ResolveGame();
                    if (ffxiDir != null)
                    {
                        msg.Text = "Installed! Next click \"Update game\" and let PlayOnline check files, then press PLAY. (You can delete the ffxi-installer folder.)";
                    }
                    else msg.Text = "Setup finished but the game wasn't found. If you cancelled, click INSTALL FFXI again (finished downloads are kept).";
                }));
            }
            catch (Exception ex)
            {
                BeginInvoke((Action)(() => { installing = false; bar.Visible = false; ResolveGame(); msg.Text = "Install stopped: " + ex.Message + " Click INSTALL FFXI to resume."; }));
            }
        });
    }

    void Ui(Action a)
    {
        try { BeginInvoke((Action)(() => { try { a(); } catch { } })); } catch { }
    }

    void SetBar(long done, long total)
    {
        int v = total > 0 ? (int)(done * 1000 / total) : 0;
        bar.Value = Math.Max(bar.Minimum, Math.Min(bar.Maximum, v));
    }

    static bool SignedBySquareEnix(string file)
    {
        try
        {
            var cert = System.Security.Cryptography.X509Certificates.X509Certificate.CreateFromSignedFile(file);
            return cert != null && cert.Subject.IndexOf("SQUARE ENIX", StringComparison.OrdinalIgnoreCase) >= 0;
        }
        catch { return false; }
    }

    static bool GameRegistered()
    {
        try
        {
            using (var k = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32))
            using (var f = k.OpenSubKey(@"SOFTWARE\PlayOnlineUS\InstallFolder"))
            {
                var a = f == null ? null : f.GetValue("0001") as string;
                return a != null && File.Exists(Path.Combine(a.TrimEnd('\\'), "FFXiMain.dll"));
            }
        }
        catch { return false; }
    }

    // ---------- saved login (DPAPI, current Windows user only) ----------
    string CredPath { get { return Path.Combine(DataDir, "login.dat"); } }

    string EnhancedPath { get { return Path.Combine(DataDir, "enhanced-ui.txt"); } }

    void SaveEnhanced()
    {
        try { Directory.CreateDirectory(DataDir); File.WriteAllText(EnhancedPath, enhanced.Checked ? "1" : "0"); } catch { }
    }

    // Startup script for Ashita: the plain FFXI interface unless Enhanced UI is ticked.
    string StartupScript()
    {
        if (enhanced.Checked && File.Exists(Path.Combine(Root, @"Ashita\scripts\windcrest-enhanced.txt"))) return "windcrest-enhanced.txt";
        return "windcrest.txt";
    }

    void LoadSaved()
    {
        try { enhanced.Checked = File.Exists(EnhancedPath) && File.ReadAllText(EnhancedPath).Trim() == "1"; } catch { }
        try
        {
            if (!File.Exists(CredPath)) return;
            var raw = ProtectedData.Unprotect(File.ReadAllBytes(CredPath), null, DataProtectionScope.CurrentUser);
            var parts = Encoding.UTF8.GetString(raw).Split(new[] { '\n' }, 2);
            user.Text = parts[0];
            if (parts.Length > 1 && parts[1].Length > 0) { pass.Text = parts[1]; remember.Checked = true; }
        }
        catch { }
    }

    void SaveCreds()
    {
        Directory.CreateDirectory(DataDir);
        string data = user.Text.Trim() + "\n" + (remember.Checked ? pass.Text : "");
        File.WriteAllBytes(CredPath, ProtectedData.Protect(Encoding.UTF8.GetBytes(data), null, DataProtectionScope.CurrentUser));
    }
}
