using System;
using System.Diagnostics;
using System.IO;

// Stands in for winget.exe and, copied under the name pwsh.exe, for the PowerShell 7 that WinGet would install.
// As winget.exe it logs its own path and its arguments. Its "install" puts pwsh.exe where WinGet's own package puts it, unless told to
// fail or to put it nowhere. As pwsh.exe it passes its command line on to the real PowerShell 7, whose path the case supplies. When the
// case names a version, the real PowerShell 7 answers the wrapper's first question as if it had that version. The version "none" stands
// for a pwsh.exe that Windows does not let start.
public static class StubPluriBotWinget
{
    public static int Main(string[] arguments)
    {
        string self = Process.GetCurrentProcess().MainModule.FileName;
        if (string.Equals(Path.GetFileName(self), "pwsh.exe", StringComparison.OrdinalIgnoreCase))
        {
            return Forward();
        }

        File.AppendAllText(Required("PLURI_BOT_TEST_WINGET_LOG"), self + "|" + string.Join(" ", arguments) + "\r\n");
        if (arguments[0] == "source")
        {
            // A later source stands for a policy that replaces the source after the first check.
            string later = Environment.GetEnvironmentVariable("PLURI_BOT_TEST_WINGET_SOURCE_LATER");
            bool listed = File.ReadAllText(Required("PLURI_BOT_TEST_WINGET_LOG")).Contains("|list ");
            string source = later != null && listed ? later : Required("PLURI_BOT_TEST_WINGET_SOURCE");
            if (source == "none")
            {
                return -1978335212;
            }

            Console.WriteLine(source);

            return 0;
        }

        if (arguments[0] == "list")
        {
            return int.Parse(Required("PLURI_BOT_TEST_WINGET_LIST"));
        }

        int code = int.Parse(Required("PLURI_BOT_TEST_WINGET_INSTALL"));
        if (code == 0 && Environment.GetEnvironmentVariable("PLURI_BOT_TEST_WINGET_HIDE") == null)
        {
            string folder = Path.Combine(Required("LOCALAPPDATA"), @"Microsoft\WindowsApps");
            Directory.CreateDirectory(folder);
            File.Copy(self, Path.Combine(folder, "pwsh.exe"));
        }

        return code;
    }

    private static int Forward()
    {
        // The command line as it stands, without the program name in front, so no argument is quoted anew.
        string line = Environment.CommandLine;
        string version = Environment.GetEnvironmentVariable("PLURI_BOT_TEST_PWSH_VERSION");
        if (version == "none")
        {
            return 1;
        }

        if (version != null)
        {
            line = line.Replace("$PSVersionTable.PSVersion", "([semver]'" + version + "')");
        }

        if (line.Contains("-SelfPath"))
        {
            // The payload takes its arguments from these variables, so they show what the wrapper hands on.
            File.WriteAllText(Required("PLURI_BOT_TEST_ARGUMENTS"), Environment.GetEnvironmentVariable("PLURI_BOT_INPUT_COUNT") + "|" + Environment.GetEnvironmentVariable("PLURI_BOT_INPUT_1"));
        }

        int end = line[0] == '"' ? line.IndexOf('"', 1) + 1 : line.IndexOf(' ');
        var start = new ProcessStartInfo(Required("PLURI_BOT_TEST_PWSH"), end <= 0 ? "" : line.Substring(end).TrimStart());
        start.UseShellExecute = false;
        using (Process process = Process.Start(start))
        {
            process.WaitForExit();

            return process.ExitCode;
        }
    }

    private static string Required(string name)
    {
        string value = Environment.GetEnvironmentVariable(name);
        if (string.IsNullOrEmpty(value))
        {
            throw new InvalidOperationException(name + " is not set.");
        }

        return value;
    }
}
