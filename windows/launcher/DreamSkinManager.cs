using System;
using System.Diagnostics;
using System.IO;
using System.Collections.Generic;
using System.Windows.Forms;

internal static class DreamSkinManagerLauncher
{
    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            string baseDirectory = AppDomain.CurrentDomain.BaseDirectory;
            List<string> candidates = new List<string>
            {
                Path.Combine(baseDirectory, "windows", "scripts", "theme-manager.ps1"),
                Path.Combine(baseDirectory, "scripts", "theme-manager.ps1")
            };
            DirectoryInfo cursor = new DirectoryInfo(baseDirectory);
            for (int depth = 0; depth < 8 && cursor != null; depth++, cursor = cursor.Parent)
            {
                candidates.Add(Path.Combine(cursor.FullName, "windows", "scripts", "theme-manager.ps1"));
                candidates.Add(Path.Combine(cursor.FullName, "runtime-data", "engine", "scripts", "theme-manager.ps1"));
            }

            string script = null;
            foreach (string candidate in candidates)
            {
                if (File.Exists(candidate))
                {
                    script = Path.GetFullPath(candidate);
                    break;
                }
            }
            if (script == null)
            {
                throw new FileNotFoundException("找不到主题管理器文件。请完整解压安装包后再运行。", "theme-manager.ps1");
            }

            string powershell = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(powershell))
            {
                powershell = "powershell.exe";
            }

            bool selfTest = Array.Exists(args, value =>
                string.Equals(value, "--self-test", StringComparison.OrdinalIgnoreCase));
            ProcessStartInfo startInfo = new ProcessStartInfo
            {
                FileName = powershell,
                Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File " +
                    Quote(script) + " -BundleRoot " + Quote(baseDirectory) + (selfTest ? " -SelfTest" : ""),
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
                WorkingDirectory = baseDirectory
            };
            Process process = Process.Start(startInfo);
            if (selfTest)
            {
                if (!process.WaitForExit(30000))
                {
                    return 2;
                }
                return process.ExitCode;
            }
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Dream Skin 主题管理器",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string Quote(string value)
    {
        if (value.IndexOf('"') >= 0)
        {
            throw new ArgumentException("路径中不能包含双引号。");
        }
        return "\"" + value.TrimEnd('\\').Replace("\\", "\\") + "\"";
    }
}
