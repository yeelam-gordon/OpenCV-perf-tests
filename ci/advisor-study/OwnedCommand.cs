using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

namespace OpenCvAdvisorExperiment
{
    public sealed class CommandResult
    {
        public string Command { get; set; }
        public int ExitCode { get; set; }
        public string ExitCodeHex { get; set; }
        public double Seconds { get; set; }
        public bool TimedOut { get; set; }
        public int[] ClosedJobProcessIds { get; set; }
    }

    public static class OwnedCommand
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct SecurityAttributes
        {
            public int Length;
            public IntPtr Descriptor;
            [MarshalAs(UnmanagedType.Bool)] public bool Inherit;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct StartupInfo
        {
            public int Size;
            public string Reserved, Desktop, Title;
            public int X, Y, XSize, YSize, XChars, YChars, Fill, Flags;
            public short Show, ReservedSize;
            public IntPtr ReservedBytes, Input, Output, Error;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct ProcessInformation
        {
            public IntPtr Process, Thread;
            public int ProcessId, ThreadId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimits
        {
            public long ProcessTime, JobTime;
            public uint Flags;
            public UIntPtr MinWorkingSet, MaxWorkingSet;
            public uint ActiveProcesses;
            public UIntPtr Affinity;
            public uint Priority, Scheduling;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct IoCounters
        {
            public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct ExtendedLimits
        {
            public BasicLimits Basic;
            public IoCounters Io;
            public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetInformationJobObject(IntPtr job, int informationClass, ref ExtendedLimits information, int size);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool QueryInformationJobObject(IntPtr job, int informationClass, IntPtr information, int size, IntPtr returnedLength);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool TerminateJobObject(IntPtr job, uint exitCode);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CreateProcess(string application, StringBuilder command, IntPtr processAttributes,
            IntPtr threadAttributes, bool inherit, uint flags, IntPtr environment, string directory,
            ref StartupInfo startup, out ProcessInformation process);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateFile(string path, uint access, uint share, ref SecurityAttributes attributes,
            uint creation, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint ResumeThread(IntPtr thread);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetExitCodeProcess(IntPtr process, out uint exitCode);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool TerminateProcess(IntPtr process, uint exitCode);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inherit, int processId);
        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);

        private static string Quote(string value)
        {
            var text = new StringBuilder("\"");
            int slashes = 0;
            foreach (char c in value)
            {
                if (c == '\\') { slashes++; continue; }
                text.Append('\\', c == '"' ? slashes * 2 + 1 : slashes);
                text.Append(c);
                slashes = 0;
            }
            text.Append('\\', slashes * 2);
            return text.Append('"').ToString();
        }

        public static string FormatCommand(string file, string[] arguments)
        {
            var command = new StringBuilder(Quote(file));
            foreach (string argument in arguments) command.Append(' ').Append(Quote(argument));
            return command.ToString();
        }

        public static CommandResult Run(string file, string[] arguments, string stdout, string stderr,
            string directory, int timeoutSeconds)
        {
            IntPtr job = IntPtr.Zero, output = IntPtr.Zero, error = IntPtr.Zero, input = IntPtr.Zero;
            ProcessInformation process = default;
            var ownedHandles = new List<IntPtr>();
            bool assigned = false, started = false, finished = false;
            var timer = new Stopwatch();
            try
            {
                job = CreateJobObject(IntPtr.Zero, null);
                if (job == IntPtr.Zero) throw new Win32Exception();
                var limits = new ExtendedLimits();
                limits.Basic.Flags = 0x2000; // Kill only this command's job members when its handle closes.
                if (!SetInformationJobObject(job, 9, ref limits, Marshal.SizeOf<ExtendedLimits>()))
                    throw new Win32Exception();
                var attributes = new SecurityAttributes { Length = Marshal.SizeOf<SecurityAttributes>(), Inherit = true };
                output = CreateFile(stdout, 0x40000000, 1, ref attributes, 2, 0x80, IntPtr.Zero);
                error = CreateFile(stderr, 0x40000000, 1, ref attributes, 2, 0x80, IntPtr.Zero);
                input = CreateFile("NUL", 0x80000000, 3, ref attributes, 3, 0x80, IntPtr.Zero);
                if (output == new IntPtr(-1) || error == new IntPtr(-1) || input == new IntPtr(-1))
                    throw new Win32Exception();
                var startup = new StartupInfo {
                    Size = Marshal.SizeOf<StartupInfo>(), Flags = 0x100,
                    Input = input, Output = output, Error = error
                };
                string command = FormatCommand(file, arguments);
                timer.Start();
                if (!CreateProcess(file, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, true,
                    0x08000004, IntPtr.Zero, directory, ref startup, out process))
                    throw new Win32Exception();
                started = true;
                if (!AssignProcessToJobObject(job, process.Process)) throw new Win32Exception();
                assigned = true;
                if (ResumeThread(process.Thread) == uint.MaxValue) throw new Win32Exception();
                uint wait = WaitForSingleObject(process.Process, checked((uint)timeoutSeconds * 1000));
                timer.Stop();
                if (wait != 0 && wait != 258) throw new Win32Exception();
                bool timedOut = wait == 258;
                if (timedOut)
                {
                    if (!TerminateJobObject(job, 1460)) throw new Win32Exception();
                    WaitForSingleObject(process.Process, uint.MaxValue);
                }
                if (!GetExitCodeProcess(process.Process, out uint code)) throw new Win32Exception();
                finished = true;
                int[] remaining = Array.Empty<int>();
                IntPtr buffer = Marshal.AllocHGlobal(8 + 4096 * IntPtr.Size);
                try
                {
                    if (QueryInformationJobObject(job, 3, buffer, 8 + 4096 * IntPtr.Size, IntPtr.Zero))
                    {
                        int count = Marshal.ReadInt32(buffer, 4);
                        remaining = new int[count];
                        for (int i = 0; i < count; i++)
                        {
                            remaining[i] = unchecked((int)Marshal.ReadIntPtr(buffer, 8 + i * IntPtr.Size).ToInt64());
                            IntPtr handle = OpenProcess(0x00100000, false, remaining[i]);
                            if (handle != IntPtr.Zero) ownedHandles.Add(handle);
                        }
                    }
                }
                finally { Marshal.FreeHGlobal(buffer); }
                return new CommandResult {
                    Command = command, ExitCode = unchecked((int)code), ExitCodeHex = "0x" + code.ToString("X8"),
                    Seconds = timer.Elapsed.TotalSeconds, TimedOut = timedOut, ClosedJobProcessIds = remaining
                };
            }
            finally
            {
                timer.Stop();
                if (started && !assigned)
                {
                    TerminateProcess(process.Process, 1);
                    WaitForSingleObject(process.Process, uint.MaxValue);
                }
                else if (started && !finished && assigned) TerminateJobObject(job, 1);
                if (job != IntPtr.Zero) CloseHandle(job);
                foreach (IntPtr handle in ownedHandles)
                {
                    WaitForSingleObject(handle, 10000);
                    CloseHandle(handle);
                }
                if (process.Thread != IntPtr.Zero) CloseHandle(process.Thread);
                if (process.Process != IntPtr.Zero) CloseHandle(process.Process);
                foreach (IntPtr handle in new[] { output, error, input })
                    if (handle != IntPtr.Zero && handle != new IntPtr(-1)) CloseHandle(handle);
            }
        }
    }
}
