using System;
using System.IO;
using System.Diagnostics;
using System.Windows.Forms;
class Launcher {
    [STAThread]
    static int Main(string[] args) {
        string root = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "engine");
        bool test = args.Length == 1 && args[0] == "--smoke";
        var info = new ProcessStartInfo(Path.Combine(root, "pythonw.exe"),
            "-IB -X utf8 launcher.py" + (test ? " --smoke" : ""));
        info.WorkingDirectory = root;
        info.UseShellExecute = false;
        try {
            using (var child = Process.Start(info)) {
                child.WaitForExit();
                if (child.ExitCode != 0 && !test)
                    MessageBox.Show("Phillip could not start. Check %LOCALAPPDATA%\\Phillip II\\launcher.log or extract the full ZIP again.");
                return child.ExitCode;
            }
        } catch (Exception e) {
            if (!test) MessageBox.Show(e.Message, "Phillip Launcher");
            return 1;
        }
    }
}
