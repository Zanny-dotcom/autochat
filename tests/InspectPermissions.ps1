param([int[]]$ProcessIds)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ProcessSecurityInfo {
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("advapi32.dll", SetLastError=true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError=true)] static extern bool GetTokenInformation(IntPtr token, int infoClass, IntPtr info, int length, out int needed);
    [DllImport("advapi32.dll")] static extern IntPtr GetSidSubAuthorityCount(IntPtr sid);
    [DllImport("advapi32.dll")] static extern IntPtr GetSidSubAuthority(IntPtr sid, uint index);
    public static string Read(int pid) {
        IntPtr process = OpenProcess(0x1000, false, pid);
        if (process == IntPtr.Zero) return "PID " + pid + ": OpenProcess error " + Marshal.GetLastWin32Error();
        IntPtr token = IntPtr.Zero;
        try {
            if (!OpenProcessToken(process, 8, out token)) return "PID " + pid + ": OpenProcessToken error " + Marshal.GetLastWin32Error();
            int needed;
            GetTokenInformation(token, 25, IntPtr.Zero, 0, out needed);
            IntPtr data = Marshal.AllocHGlobal(needed);
            try {
                if (!GetTokenInformation(token, 25, data, needed, out needed)) return "PID " + pid + ": integrity query error " + Marshal.GetLastWin32Error();
                IntPtr sid = Marshal.ReadIntPtr(data);
                byte count = Marshal.ReadByte(GetSidSubAuthorityCount(sid));
                int integrity = Marshal.ReadInt32(GetSidSubAuthority(sid, (uint)(count - 1)));
                string level = integrity >= 0x4000 ? "System" : integrity >= 0x3000 ? "High" : integrity >= 0x2000 ? "Medium" : "Low";
                return "PID " + pid + ": " + level + " integrity (0x" + integrity.ToString("X") + ")";
            } finally { Marshal.FreeHGlobal(data); }
        } finally {
            if (token != IntPtr.Zero) CloseHandle(token);
            CloseHandle(process);
        }
    }
}
'@
foreach ($processIdToRead in $ProcessIds) { [ProcessSecurityInfo]::Read($processIdToRead) }
