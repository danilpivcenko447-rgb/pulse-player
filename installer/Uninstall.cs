using System;
using System.IO;
using System.Drawing;
using System.Diagnostics;
using System.Windows.Forms;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace PulseInstaller
{
    static class UninstallProgram
    {
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

        private const uint SHCNE_ASSOCCHANGED = 0x08000000;
        private const uint SHCNF_IDLIST = 0x0000;

        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            string appDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');

            // Подтверждение удаления
            var confirmResult = MessageBox.Show(
                "Вы действительно хотите удалить Pulse и все его компоненты с компьютера?",
                "Удаление Pulse",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Question);

            if (confirmResult != DialogResult.Yes)
                return;

            // Закрываем Pulse, если он запущен
            try
            {
                foreach (var proc in Process.GetProcessesByName("Pulse"))
                {
                    try { proc.Kill(); proc.WaitForExit(2000); } catch { }
                }
            }
            catch { }

            // 1. Удаление ярлыков
            try
            {
                string desktopLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Pulse.lnk");
                if (File.Exists(desktopLnk)) File.Delete(desktopLnk);

                string startMenuLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs", "Pulse.lnk");
                if (File.Exists(startMenuLnk)) File.Delete(startMenuLnk);
            }
            catch { }

            // 2. Удаление файловых ассоциаций из HKCU
            try
            {
                Registry.CurrentUser.DeleteSubKeyTree(@"Software\Classes\Pulse.AudioFile", false);

                string[] exts = new string[] { ".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".oga", ".opus", ".wma", ".alac", ".aiff", ".aif", ".wv", ".ape", ".mpc", ".tta", ".dsf", ".dff" };
                foreach (string ext in exts)
                {
                    try
                    {
                        using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Classes\" + ext, true))
                        {
                            if (key != null)
                            {
                                object cur = key.GetValue(null);
                                if (cur != null && cur.ToString() == "Pulse.AudioFile")
                                    key.DeleteValue(null, false);

                                using (var openWith = key.OpenSubKey("OpenWithProgids", true))
                                {
                                    if (openWith != null)
                                        openWith.DeleteValue("Pulse.AudioFile", false);
                                }
                            }
                        }
                    }
                    catch { }
                }

                Registry.CurrentUser.DeleteSubKeyTree(@"Software\Classes\Directory\shell\Pulse", false);
                Registry.CurrentUser.DeleteSubKeyTree(@"Software\Classes\Directory\Background\shell\Pulse", false);

                SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, IntPtr.Zero, IntPtr.Zero);
            }
            catch { }

            // 3. Удаление из списка установленных программ Windows (Add/Remove Programs)
            try
            {
                Registry.CurrentUser.DeleteSubKeyTree(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\Pulse", false);
            }
            catch { }

            // 4. Удаление файлов и папки (отложенное через cmd для удаления заблокированного Uninstall.exe)
            try
            {
                // Сначала удаляем все файлы, которые не заблокированы
                foreach (string file in Directory.GetFiles(appDir, "*", SearchOption.AllDirectories))
                {
                    try
                    {
                        if (!file.EndsWith("Uninstall.exe", StringComparison.OrdinalIgnoreCase))
                            File.Delete(file);
                    }
                    catch { }
                }

                // Запускаем фоновый cmd для финишного удаления папки после завершения процесса Uninstall.exe
                ProcessStartInfo psi = new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = string.Format("/c timeout /t 1 /nobreak > nul & rmdir /s /q \"{0}\"", appDir),
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden,
                    UseShellExecute = false
                };
                Process.Start(psi);
            }
            catch { }

            MessageBox.Show(
                "Pulse успешно удален с вашего компьютера.",
                "Pulse",
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
        }
    }
}
