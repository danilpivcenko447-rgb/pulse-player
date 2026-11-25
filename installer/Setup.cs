using System;
using System.IO;
using System.IO.Compression;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Diagnostics;
using System.Windows.Forms;
using System.Reflection;
using System.Threading;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace PulseInstaller
{
    public class SetupForm : Form
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

        private const uint SHCNE_ASSOCCHANGED = 0x08000000;
        private const uint SHCNF_IDLIST = 0x0000;

        // Элементы интерфейса
        private Label lblTitle;
        private Label lblSubtitle;
        private PictureBox picLogo;
        private Panel pnlHeader;

        private Label lblPath;
        private TextBox txtPath;
        private Button btnBrowse;

        private Panel pnlOptionsCard;
        private CheckBox chkDesktop;
        private CheckBox chkStartMenu;
        private CheckBox chkAssociations;
        private CheckBox chkLaunchAfter;

        private Panel pnlProgress;
        private Label lblStatus;
        private Label lblPercent;
        private SmoothProgressBar progressBar;

        private Button btnInstall;
        private Button btnCancel;
        private Label lblFooterSize;

        private bool isInstalling = false;
        private bool isFinished = false;
        private string appVersion = "2026.11.25";
        private string requiredSizeText = "~200 МБ";

        public SetupForm()
        {
            LoadAssemblyMetadata();
            InitializeComponent();
            ApplyDarkTheme();
        }

        private void LoadAssemblyMetadata()
        {
            try
            {
                var asm = Assembly.GetExecutingAssembly();
                var verAttrs = asm.GetCustomAttributes(typeof(AssemblyInformationalVersionAttribute), false);
                if (verAttrs.Length > 0)
                {
                    string v = ((AssemblyInformationalVersionAttribute)verAttrs[0]).InformationalVersion;
                    if (!string.IsNullOrWhiteSpace(v)) appVersion = v.Trim().TrimStart('v');
                }
                var descAttrs = asm.GetCustomAttributes(typeof(AssemblyDescriptionAttribute), false);
                if (descAttrs.Length > 0)
                {
                    string d = ((AssemblyDescriptionAttribute)descAttrs[0]).Description;
                    if (!string.IsNullOrWhiteSpace(d)) requiredSizeText = d.Trim();
                }
            }
            catch { }
        }

        private void InitializeComponent()
        {
            this.Text = "Установка Pulse";
            this.Size = new Size(580, 480);
            this.FormBorderStyle = FormBorderStyle.FixedDialog;
            this.MaximizeBox = false;
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = Color.FromArgb(20, 20, 24);
            this.ForeColor = Color.White;
            this.Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);

            try
            {
                this.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            }
            catch { }

            // ─── Шапка ──────────────────────────────────────────────────────────
            pnlHeader = new Panel
            {
                Dock = DockStyle.Top,
                Height = 84,
                BackColor = Color.FromArgb(26, 26, 32),
                Padding = new Padding(24, 16, 24, 16)
            };
            pnlHeader.Paint += (s, e) =>
            {
                // Акцентная полоса внизу шапки с мягким градиентом
                using (var brush = new LinearGradientBrush(
                    new Point(0, pnlHeader.Height - 2),
                    new Point(pnlHeader.Width, pnlHeader.Height - 2),
                    Color.FromArgb(139, 92, 246),
                    Color.FromArgb(236, 72, 153)))
                {
                    e.Graphics.FillRectangle(brush, 0, pnlHeader.Height - 2, pnlHeader.Width, 2);
                }
            };

            picLogo = new PictureBox
            {
                Size = new Size(48, 48),
                Location = new Point(24, 16),
                SizeMode = PictureBoxSizeMode.Zoom
            };
            try
            {
                if (this.Icon != null)
                {
                    picLogo.Image = this.Icon.ToBitmap();
                }
            }
            catch { }

            lblTitle = new Label
            {
                Text = "Pulse",
                Font = new Font("Segoe UI", 18f, FontStyle.Bold),
                ForeColor = Color.White,
                Location = new Point(84, 14),
                AutoSize = true
            };

            lblSubtitle = new Label
            {
                Text = "Десктопный музыкальный плеер • Windows x64 • v" + appVersion,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Regular),
                ForeColor = Color.FromArgb(161, 161, 170),
                Location = new Point(86, 48),
                AutoSize = true
            };

            pnlHeader.Controls.Add(picLogo);
            pnlHeader.Controls.Add(lblTitle);
            pnlHeader.Controls.Add(lblSubtitle);
            this.Controls.Add(pnlHeader);

            // ─── Выбор папки установки ───────────────────────────────────────────
            int top = 104;

            lblPath = new Label
            {
                Text = "Папка установки:",
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(212, 212, 216),
                Location = new Point(24, top),
                AutoSize = true
            };
            this.Controls.Add(lblPath);

            top += 24;
            string defaultDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Pulse");

            txtPath = new TextBox
            {
                Text = defaultDir,
                Location = new Point(24, top),
                Width = 416,
                Height = 32,
                BackColor = Color.FromArgb(32, 32, 38),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9.5f)
            };
            this.Controls.Add(txtPath);

            btnBrowse = new Button
            {
                Text = "Обзор...",
                Location = new Point(448, top - 1),
                Width = 92,
                Height = 26,
                BackColor = Color.FromArgb(44, 44, 52),
                ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat,
                Cursor = Cursors.Hand
            };
            btnBrowse.FlatAppearance.BorderColor = Color.FromArgb(63, 63, 70);
            btnBrowse.FlatAppearance.MouseOverBackColor = Color.FromArgb(63, 63, 70);
            btnBrowse.Click += (s, e) =>
            {
                using (var fbd = new FolderBrowserDialog())
                {
                    fbd.Description = "Выберите папку для установки Pulse:";
                    fbd.SelectedPath = txtPath.Text;
                    if (fbd.ShowDialog() == DialogResult.OK)
                    {
                        string chosen = fbd.SelectedPath.TrimEnd('\\', '/');
                        txtPath.Text = chosen.EndsWith("Pulse", StringComparison.OrdinalIgnoreCase)
                            ? chosen
                            : Path.Combine(chosen, "Pulse");
                    }
                }
            };
            this.Controls.Add(btnBrowse);

            // ─── Карточка опций ──────────────────────────────────────────────────
            top += 42;

            pnlOptionsCard = new Panel
            {
                Location = new Point(24, top),
                Size = new Size(516, 148),
                BackColor = Color.FromArgb(26, 26, 32),
                Padding = new Padding(16, 12, 16, 12)
            };
            pnlOptionsCard.Paint += (s, e) =>
            {
                using (var pen = new Pen(Color.FromArgb(44, 44, 52), 1))
                {
                    e.Graphics.DrawRectangle(pen, 0, 0, pnlOptionsCard.Width - 1, pnlOptionsCard.Height - 1);
                }
            };

            chkDesktop = new CheckBox
            {
                Text = "Создать ярлык на Рабочем столе",
                Checked = true,
                Location = new Point(16, 14),
                AutoSize = true,
                ForeColor = Color.FromArgb(244, 244, 245),
                Cursor = Cursors.Hand
            };

            chkStartMenu = new CheckBox
            {
                Text = "Добавить в меню «Пуск»",
                Checked = true,
                Location = new Point(16, 44),
                AutoSize = true,
                ForeColor = Color.FromArgb(244, 244, 245),
                Cursor = Cursors.Hand
            };

            chkAssociations = new CheckBox
            {
                Text = "Связать аудиофайлы с Pulse (.mp3, .flac, .wav, .m4a, .ogg...)",
                Checked = true,
                Location = new Point(16, 74),
                AutoSize = true,
                ForeColor = Color.FromArgb(244, 244, 245),
                Cursor = Cursors.Hand
            };

            chkLaunchAfter = new CheckBox
            {
                Text = "Запустить Pulse после завершения установки",
                Checked = true,
                Location = new Point(16, 104),
                AutoSize = true,
                ForeColor = Color.FromArgb(244, 244, 245),
                Cursor = Cursors.Hand
            };

            pnlOptionsCard.Controls.Add(chkDesktop);
            pnlOptionsCard.Controls.Add(chkStartMenu);
            pnlOptionsCard.Controls.Add(chkAssociations);
            pnlOptionsCard.Controls.Add(chkLaunchAfter);
            this.Controls.Add(pnlOptionsCard);

            // ─── Панель прогресса (показывается во время установки) ───────────────
            pnlProgress = new Panel
            {
                Location = new Point(24, top),
                Size = new Size(516, 148),
                BackColor = Color.FromArgb(26, 26, 32),
                Visible = false
            };
            pnlProgress.Paint += (s, e) =>
            {
                using (var pen = new Pen(Color.FromArgb(44, 44, 52), 1))
                {
                    e.Graphics.DrawRectangle(pen, 0, 0, pnlProgress.Width - 1, pnlProgress.Height - 1);
                }
            };

            lblStatus = new Label
            {
                Text = "Подготовка к установке...",
                Location = new Point(16, 36),
                Width = 380,
                ForeColor = Color.FromArgb(212, 212, 216),
                Font = new Font("Segoe UI", 9.5f),
                AutoEllipsis = true
            };

            lblPercent = new Label
            {
                Text = "0%",
                Location = new Point(410, 36),
                Width = 90,
                TextAlign = ContentAlignment.TopRight,
                ForeColor = Color.FromArgb(161, 161, 170),
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold)
            };

            progressBar = new SmoothProgressBar
            {
                Location = new Point(16, 68),
                Size = new Size(484, 14),
                BackColor = Color.FromArgb(36, 36, 44),
                AccentColor = Color.FromArgb(139, 92, 246)
            };

            pnlProgress.Controls.Add(lblStatus);
            pnlProgress.Controls.Add(lblPercent);
            pnlProgress.Controls.Add(progressBar);
            this.Controls.Add(pnlProgress);

            // ─── Нижняя панель действий ──────────────────────────────────────────
            top = 378;

            lblFooterSize = new Label
            {
                Text = "Требуется места: " + requiredSizeText,
                Location = new Point(24, top + 8),
                ForeColor = Color.FromArgb(113, 113, 122),
                Font = new Font("Segoe UI", 8.5f),
                AutoSize = true
            };
            this.Controls.Add(lblFooterSize);

            btnCancel = new Button
            {
                Text = "Отмена",
                Location = new Point(328, top),
                Width = 96,
                Height = 36,
                BackColor = Color.FromArgb(36, 36, 44),
                ForeColor = Color.FromArgb(212, 212, 216),
                FlatStyle = FlatStyle.Flat,
                Cursor = Cursors.Hand
            };
            btnCancel.FlatAppearance.BorderColor = Color.FromArgb(63, 63, 70);
            btnCancel.FlatAppearance.MouseOverBackColor = Color.FromArgb(48, 48, 58);
            btnCancel.Click += (s, e) => this.Close();
            this.Controls.Add(btnCancel);

            btnInstall = new Button
            {
                Text = "Установить",
                Location = new Point(434, top),
                Width = 106,
                Height = 36,
                BackColor = Color.FromArgb(139, 92, 246),
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 10f, FontStyle.Bold),
                FlatStyle = FlatStyle.Flat,
                Cursor = Cursors.Hand
            };
            btnInstall.FlatAppearance.BorderSize = 0;
            btnInstall.FlatAppearance.MouseOverBackColor = Color.FromArgb(124, 58, 237);
            btnInstall.FlatAppearance.MouseDownBackColor = Color.FromArgb(109, 40, 217);
            btnInstall.Click += BtnInstall_Click;
            this.Controls.Add(btnInstall);
        }

        private void ApplyDarkTheme()
        {
            try
            {
                int darkMode = 1;
                DwmSetWindowAttribute(this.Handle, 20, ref darkMode, sizeof(int));
                DwmSetWindowAttribute(this.Handle, 19, ref darkMode, sizeof(int));
            }
            catch { }
        }

        private void BtnInstall_Click(object sender, EventArgs e)
        {
            if (isFinished)
            {
                this.Close();
                return;
            }

            if (isInstalling)
                return;

            string targetDir = txtPath.Text.Trim();
            if (string.IsNullOrEmpty(targetDir))
            {
                MessageBox.Show("Укажите папку для установки Pulse.", "Ошибка", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            // Проверяем, не запущен ли Pulse
            try
            {
                var procs = Process.GetProcessesByName("Pulse");
                if (procs.Length > 0)
                {
                    var res = MessageBox.Show(
                        "Pulse сейчас запущен. Закрыть его для продолжения установки?",
                        "Pulse запущен",
                        MessageBoxButtons.YesNo,
                        MessageBoxIcon.Question);

                    if (res == DialogResult.Yes)
                    {
                        foreach (var p in procs)
                        {
                            try { p.Kill(); p.WaitForExit(2000); } catch { }
                        }
                    }
                    else
                    {
                        return;
                    }
                }
            }
            catch { }

            // Переключаем интерфейс в режим установки
            isInstalling = true;
            btnBrowse.Enabled = false;
            txtPath.Enabled = false;
            btnCancel.Enabled = false;
            btnInstall.Enabled = false;
            btnInstall.BackColor = Color.FromArgb(60, 60, 70);

            pnlOptionsCard.Visible = false;
            pnlProgress.Visible = true;

            // Запускаем фоновую установку
            Thread worker = new Thread(() => PerformInstall(targetDir))
            {
                IsBackground = true
            };
            worker.Start();
        }

        private void UpdateProgress(int percent, string status)
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke(new Action<int, string>(UpdateProgress), percent, status);
                return;
            }

            progressBar.Value = Math.Max(0, Math.Min(100, percent));
            lblPercent.Text = percent + "%";
            if (!string.IsNullOrEmpty(status))
            {
                lblStatus.Text = status;
            }
        }

        private void PerformInstall(string targetDir)
        {
            try
            {
                UpdateProgress(5, "Создание папки назначения...");
                if (!Directory.Exists(targetDir))
                {
                    Directory.CreateDirectory(targetDir);
                }

                UpdateProgress(10, "Подготовка архива файлов...");

                // 1. Поиск ресурса архива
                Stream zipStream = Assembly.GetExecutingAssembly().GetManifestResourceStream("PulsePayload.zip");

                // Если не найден встроенный ресурс, ищем внешний Pulse.zip рядом с установщиком
                if (zipStream == null)
                {
                    string fallbackZip = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Pulse.zip");
                    if (File.Exists(fallbackZip))
                    {
                        zipStream = File.OpenRead(fallbackZip);
                    }
                }

                if (zipStream == null)
                {
                    throw new Exception("Не найден встроенный архив PulsePayload.zip. Пересоберите установщик с помощью deploy.ps1.");
                }

                using (zipStream)
                using (ZipArchive archive = new ZipArchive(zipStream, ZipArchiveMode.Read))
                {
                    int total = archive.Entries.Count;
                    int current = 0;

                    foreach (var entry in archive.Entries)
                    {
                        current++;
                        if (string.IsNullOrEmpty(entry.Name) && (entry.FullName.EndsWith("/") || entry.FullName.EndsWith("\\")))
                        {
                            continue;
                        }

                        string relEntry = entry.FullName.Replace('/', Path.DirectorySeparatorChar).TrimStart(Path.DirectorySeparatorChar);
                        string destinationPath = Path.GetFullPath(Path.Combine(targetDir, relEntry));
                        string fullTargetRoot = Path.GetFullPath(targetDir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                        if (!destinationPath.StartsWith(fullTargetRoot, StringComparison.OrdinalIgnoreCase))
                        {
                            continue;
                        }
                        string destDir = Path.GetDirectoryName(destinationPath);
                        if (!Directory.Exists(destDir))
                        {
                            Directory.CreateDirectory(destDir);
                        }

                        entry.ExtractToFile(destinationPath, true);

                        int pct = 10 + (int)(((double)current / total) * 75.0);
                        string fileName = Path.GetFileName(destinationPath);
                        UpdateProgress(pct, "Распаковка: " + fileName);
                    }
                }

                // 2. Создание ярлыков
                UpdateProgress(88, "Создание ярлыков...");
                string exePath = Path.Combine(targetDir, "Pulse.exe");

                if (chkDesktop.Checked)
                {
                    string desktopPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Pulse.lnk");
                    CreateShortcut(desktopPath, exePath, targetDir, "Pulse — Музыкальный плеер");
                }

                if (chkStartMenu.Checked)
                {
                    string startMenuFolder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs");
                    if (!Directory.Exists(startMenuFolder)) Directory.CreateDirectory(startMenuFolder);
                    string startMenuPath = Path.Combine(startMenuFolder, "Pulse.lnk");
                    CreateShortcut(startMenuPath, exePath, targetDir, "Pulse — Музыкальный плеер");
                }

                // 3. Файловые ассоциации
                if (chkAssociations.Checked)
                {
                    UpdateProgress(92, "Регистрация ассоциаций аудиофайлов...");
                    RegisterFileAssociations(exePath, targetDir);
                }

                // 4. Регистрация в списке программ Windows (Установка и удаление программ)
                UpdateProgress(96, "Регистрация в системе Windows...");
                RegisterUninstall(targetDir, exePath);

                UpdateProgress(100, "Установка успешно завершена!");

                // Завершение
                this.BeginInvoke(new Action(() =>
                {
                    isInstalling = false;
                    isFinished = true;
                    btnInstall.Enabled = true;
                    btnInstall.Text = "Готово";
                    btnInstall.BackColor = Color.FromArgb(139, 92, 246);
                    btnCancel.Visible = false;

                    if (chkLaunchAfter.Checked && File.Exists(exePath))
                    {
                        try
                        {
                            Process.Start(new ProcessStartInfo
                            {
                                FileName = exePath,
                                WorkingDirectory = targetDir
                            });
                        }
                        catch { }
                    }
                }));
            }
            catch (Exception ex)
            {
                this.BeginInvoke(new Action(() =>
                {
                    isInstalling = false;
                    btnCancel.Enabled = true;
                    btnInstall.Enabled = true;
                    btnInstall.Text = "Повторить";
                    btnInstall.BackColor = Color.FromArgb(139, 92, 246);
                    lblStatus.Text = "Ошибка установки: " + ex.Message;
                    MessageBox.Show("Произошла ошибка при установке Pulse:\n\n" + ex.Message, "Ошибка установки", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }));
            }
        }

        private void CreateShortcut(string shortcutPath, string targetPath, string workingDir, string description)
        {
            try
            {
                Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                if (shellType == null) return;
                dynamic shell = Activator.CreateInstance(shellType);
                dynamic shortcut = shell.CreateShortcut(shortcutPath);
                shortcut.TargetPath = targetPath;
                shortcut.WorkingDirectory = workingDir;
                shortcut.Description = description;
                shortcut.IconLocation = targetPath + ",0";
                shortcut.Save();
            }
            catch { }
        }

        private void RegisterFileAssociations(string exePath, string appDir)
        {
            try
            {
                string iconPath = Path.Combine(appDir, "resources", "icon.ico");
                if (!File.Exists(iconPath)) iconPath = exePath + ",0";

                // 1. ProgID
                using (var progIdKey = Registry.CurrentUser.CreateSubKey(@"Software\Classes\Pulse.AudioFile"))
                {
                    if (progIdKey != null)
                    {
                        progIdKey.SetValue(null, "Аудиофайл Pulse");
                        using (var iconKey = progIdKey.CreateSubKey("DefaultIcon"))
                        {
                            if (iconKey != null) iconKey.SetValue(null, "\"" + iconPath + "\"");
                        }
                        using (var cmdKey = progIdKey.CreateSubKey(@"shell\open\command"))
                        {
                            if (cmdKey != null) cmdKey.SetValue(null, "\"" + exePath + "\" \"%1\"");
                        }
                    }
                }

                // 2. Расширения
                string[] exts = new string[] { ".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".oga", ".opus", ".wma", ".alac", ".aiff", ".aif", ".wv", ".ape", ".mpc", ".tta", ".dsf", ".dff" };
                foreach (string ext in exts)
                {
                    using (var extKey = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + ext))
                    {
                        if (extKey != null)
                        {
                            extKey.SetValue(null, "Pulse.AudioFile");
                            using (var openWith = extKey.CreateSubKey("OpenWithProgids"))
                            {
                                if (openWith != null) openWith.SetValue("Pulse.AudioFile", new byte[0]);
                            }
                        }
                    }
                }

                // 3. Контекстное меню папок
                using (var dirKey = Registry.CurrentUser.CreateSubKey(@"Software\Classes\Directory\shell\Pulse"))
                {
                    if (dirKey != null)
                    {
                        dirKey.SetValue(null, "Воспроизвести в Pulse");
                        dirKey.SetValue("Icon", "\"" + iconPath + "\"");
                        using (var cmd = dirKey.CreateSubKey("command"))
                        {
                            if (cmd != null) cmd.SetValue(null, "\"" + exePath + "\" \"%1\"");
                        }
                    }
                }

                using (var dirBgKey = Registry.CurrentUser.CreateSubKey(@"Software\Classes\Directory\Background\shell\Pulse"))
                {
                    if (dirBgKey != null)
                    {
                        dirBgKey.SetValue(null, "Воспроизвести папку в Pulse");
                        dirBgKey.SetValue("Icon", "\"" + iconPath + "\"");
                        using (var cmd = dirBgKey.CreateSubKey("command"))
                        {
                            if (cmd != null) cmd.SetValue(null, "\"" + exePath + "\" \"%V\"");
                        }
                    }
                }

                SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, IntPtr.Zero, IntPtr.Zero);
            }
            catch { }
        }

        private void RegisterUninstall(string targetDir, string exePath)
        {
            try
            {
                string uninstallerPath = Path.Combine(targetDir, "Uninstall.exe");
                string keyPath = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Pulse";

                using (var key = Registry.CurrentUser.CreateSubKey(keyPath))
                {
                    if (key != null)
                    {
                        key.SetValue("DisplayName", "Pulse");
                        key.SetValue("DisplayVersion", appVersion);
                        key.SetValue("Publisher", "Pulse Team");
                        key.SetValue("DisplayIcon", exePath + ",0");
                        key.SetValue("UninstallString", "\"" + uninstallerPath + "\"");
                        key.SetValue("InstallLocation", targetDir);
                        key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                        key.SetValue("NoRepair", 1, RegistryValueKind.DWord);

                        long sizeKB = 210000;
                        try
                        {
                            long totalBytes = 0;
                            foreach (var file in Directory.GetFiles(targetDir, "*", SearchOption.AllDirectories))
                            {
                                totalBytes += new FileInfo(file).Length;
                            }
                            sizeKB = totalBytes / 1024;
                        }
                        catch { }
                        key.SetValue("EstimatedSize", (int)sizeKB, RegistryValueKind.DWord);
                    }
                }
            }
            catch { }
        }
    }

    // Кастомный плавный прогресс-бар в темном стиле Pulse
    public class SmoothProgressBar : Control
    {
        private int m_value = 0;
        public int Value
        {
            get { return m_value; }
            set
            {
                m_value = Math.Max(0, Math.Min(100, value));
                this.Invalidate();
            }
        }

        public Color AccentColor { get; set; }

        public SmoothProgressBar()
        {
            this.AccentColor = Color.FromArgb(139, 92, 246);
            this.SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;

            // Фон
            using (var bgBrush = new SolidBrush(this.BackColor))
            {
                e.Graphics.FillRectangle(bgBrush, 0, 0, this.Width, this.Height);
            }

            // Заполнение
            if (m_value > 0)
            {
                int fillWidth = (int)((this.Width * m_value) / 100.0);
                if (fillWidth > 0)
                {
                    using (var fillBrush = new LinearGradientBrush(
                        new Point(0, 0),
                        new Point(this.Width, 0),
                        this.AccentColor,
                        Color.FromArgb(236, 72, 153)))
                    {
                        e.Graphics.FillRectangle(fillBrush, 0, 0, fillWidth, this.Height);
                    }
                }
            }
        }
    }

    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new SetupForm());
        }
    }
}
