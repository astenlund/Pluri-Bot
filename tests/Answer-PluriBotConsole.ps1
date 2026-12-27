param([Parameter(Mandatory)][string]$RequestPath)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Runs one command line of cmd.exe in this process's own console and types answers into it, for a case that needs a console that a person
# could answer. The case starts this script in a new console on the hidden desktop. The request names the command line, whether cmd.exe gets /u, the files that
# take its output, and the answers: each is typed once its text has appeared on the screen or in the output. The result file gets the exit
# code, or -1 after a timeout, for each answer whether the command was still waiting a moment after the text appeared, and the text that
# the screen showed before the last answer.
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class PluriBotConsoleKeys
{
    [StructLayout(LayoutKind.Explicit, CharSet = CharSet.Unicode)]
    private struct InputRecord
    {
        [FieldOffset(0)] public ushort EventType;
        [FieldOffset(4)] public int KeyDown;
        [FieldOffset(8)] public ushort RepeatCount;
        [FieldOffset(10)] public ushort VirtualKeyCode;
        [FieldOffset(12)] public ushort VirtualScanCode;
        [FieldOffset(14)] public char Character;
        [FieldOffset(16)] public uint ControlKeyState;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr GetStdHandle(int handle);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, EntryPoint = "WriteConsoleInputW", SetLastError = true)]
    private static extern bool WriteConsoleInput(IntPtr handle, InputRecord[] records, uint length, out uint written);

    public static void Type(string text)
    {
        var records = new InputRecord[text.Length * 2];
        for (int index = 0; index < records.Length; index++)
        {
            char character = text[index / 2];
            records[index].EventType = 1;
            records[index].KeyDown = index % 2 == 0 ? 1 : 0;
            records[index].RepeatCount = 1;
            records[index].VirtualKeyCode = character == '\r' ? (ushort)13 : (ushort)char.ToUpperInvariant(character);
            records[index].Character = character;
        }

        uint written;
        if (!WriteConsoleInput(GetStdHandle(-10), records, (uint)records.Length, out written)) { throw new Win32Exception(); }
    }
}
'@

function Read-Output {
    param([Parameter(Mandatory)][string]$Path)

    if (-not [IO.File]::Exists($Path)) { return '' }
    $reader = [IO.StreamReader]::new([IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete'))
    # A command started with cmd /u writes UTF-16, whose zero bytes would hide the text.
    try { return $reader.ReadToEnd().Replace([string][char]0, '') }
    finally { $reader.Dispose() }
}

function Read-Screen {
    # The rows join without a separator, so a line that wraps reads as one line.
    $console = $Host.UI.RawUI
    $cells = $console.GetBufferContents([Management.Automation.Host.Rectangle]::new(0, 0, $console.BufferSize.Width - 1, $console.CursorPosition.Y))

    return -join @($cells | ForEach-Object { $_.Character })
}

$request = Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json
$result = [ordered]@{ ExitCode = -1; Waited = [Collections.Generic.List[bool]]::new(); Screen = ''; Error = '' }
try {
    $start = [Diagnostics.ProcessStartInfo]::new('cmd.exe', ($(if ($request.Utf16) { '/u ' }) + '/d /s /c "(' + $request.CommandLine + ') >"' + $request.Output + '" 2>"' + $request.Errors + '""'))
    $start.UseShellExecute = $false
    $start.WorkingDirectory = $request.WorkingDirectory
    foreach ($variable in $request.Environment.PSObject.Properties) {
        if ($null -eq $variable.Value) { [void]$start.Environment.Remove($variable.Name) }
        else { $start.Environment[$variable.Name] = [string]$variable.Value }
    }
    $process = [Diagnostics.Process]::Start($start)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    foreach ($answer in @($request.Answers)) {
        while (-not $process.HasExited -and -not (($result.Screen = Read-Screen) + (Read-Output $request.Output) + (Read-Output $request.Errors)).Contains([string]$answer.After, [StringComparison]::Ordinal)) {
            if ($clock.Elapsed.TotalSeconds -gt 90) { throw "The command never wrote [$($answer.After)]." }
            Start-Sleep -Milliseconds 100
        }
        $result.Waited.Add(-not $process.WaitForExit(700))
        if ($process.HasExited) { break }
        [PluriBotConsoleKeys]::Type([string]$answer.Keys)
    }
    if (-not $process.WaitForExit(90000)) { throw 'The command did not end after its last answer.' }
    $result.ExitCode = $process.ExitCode
}
catch {
    $result.Error = $_.Exception.Message
    if ($null -ne (Get-Variable process -ValueOnly -ErrorAction Ignore) -and -not $process.HasExited) { $process.Kill($true) }
}
[IO.File]::WriteAllText($request.Result, ($result | ConvertTo-Json))
