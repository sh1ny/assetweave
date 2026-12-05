param(
  [Parameter(Mandatory = $true)][string]$Executable,
  [Parameter(Mandatory = $true)][string]$Scratch
)
$ErrorActionPreference = 'Stop'

# Register for the exact PID before resuming the process. Checking for a window
# after the child exits cannot catch a window that appeared briefly.
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class ContenderWindowWatch {
    [StructLayout(LayoutKind.Sequential)]
    struct Startup {
        public int Size;
        public IntPtr Reserved, Desktop, Title;
        public int X, Y, Width, Height, ConsoleX, ConsoleY, Fill, Flags;
        public short Show, ReservedSize;
        public IntPtr ReservedData, Input, Output, Error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Child {
        public IntPtr Process, Thread;
        public uint Pid, Tid;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Message {
        public IntPtr Window;
        public uint Id;
        public UIntPtr WParam;
        public IntPtr LParam;
        public uint Time;
        public int X, Y;
        public uint Private;
    }
    delegate void WinEvent(IntPtr hook, uint type, IntPtr window, int item,
                           int child, uint thread, uint time);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string application, string args, IntPtr pa, IntPtr ta,
        bool inherit, uint flags, IntPtr env, string cwd, ref Startup startup, out Child child);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll")]
    static extern bool TerminateProcess(IntPtr process, uint code);
    [DllImport("kernel32.dll")]
    static extern uint WaitForSingleObject(IntPtr handle, uint timeout);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetExitCodeProcess(IntPtr process, out uint code);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetWinEventHook(uint first, uint last, IntPtr module,
        WinEvent callback, uint process, uint thread, uint flags);
    [DllImport("user32.dll")]
    static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("user32.dll")]
    static extern IntPtr GetAncestor(IntPtr window, uint flag);
    [DllImport("user32.dll")]
    static extern bool PeekMessage(out Message message, IntPtr window, uint min, uint max, uint flags);
    [DllImport("user32.dll")]
    static extern IntPtr DispatchMessage(ref Message message);
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint MsgWaitForMultipleObjects(uint count, IntPtr[] handles,
        bool waitAll, uint timeout, uint wakeMask);

    static void DrainMessages() {
        Message message;
        while (PeekMessage(out message, IntPtr.Zero, 0, 0, 1)) DispatchMessage(ref message);
    }

    public static void Check(string exe, string cwd, uint expected) {
        const uint createSuspended = 4, windowShow = 0x8002, root = 2;
        // Establish the thread's queue before opening the hook.
        DrainMessages();
        var startup = new Startup { Size = Marshal.SizeOf(typeof(Startup)) };
        Child child;
        if (!CreateProcess(exe, null, IntPtr.Zero, IntPtr.Zero, false,
                           createSuspended, IntPtr.Zero, cwd, ref startup, out child)) {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        var shown = false;
        WinEvent watcher = (hook, type, window, item, id, thread, time) => {
            if (item != 0 || id != 0 || window == IntPtr.Zero) return;
            var ancestor = GetAncestor(window, root);
            // The window might already have gone by the time the event arrives.
            if (ancestor == window || ancestor == IntPtr.Zero) shown = true;
        };
        var subscription = IntPtr.Zero;
        try {
            subscription = SetWinEventHook(windowShow, windowShow, IntPtr.Zero,
                                            watcher, child.Pid, 0, 0);
            if (subscription == IntPtr.Zero || ResumeThread(child.Thread) == uint.MaxValue)
                throw new Win32Exception(Marshal.GetLastWin32Error());
            var handles = new[] {child.Process};
            var guard = Stopwatch.StartNew();
            while (true) {
                long remaining = 240000 - guard.ElapsedMilliseconds;
                if (remaining <= 0) throw new TimeoutException("The contender did not exit.");
                uint state = MsgWaitForMultipleObjects(1, handles, false, (uint)remaining, 0x04ff);
                DrainMessages();
                if (state == 0) break;
                if (state == 258) throw new TimeoutException("The contender did not exit.");
                if (state != 1) throw new Win32Exception(Marshal.GetLastWin32Error());
                if (shown) throw new InvalidOperationException("The contender showed a window.");
            }
            uint code;
            if (!GetExitCodeProcess(child.Process, out code))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (shown) throw new InvalidOperationException("The contender showed a window.");
            if (code != expected)
                throw new InvalidOperationException("Contender exit " + code + "; expected " + expected + ".");
        } finally {
            if (subscription != IntPtr.Zero) UnhookWinEvent(subscription);
            if (WaitForSingleObject(child.Process, 0) != 0) {
                TerminateProcess(child.Process, 1);
                WaitForSingleObject(child.Process, 0xffffffff);
            }
            CloseHandle(child.Thread);
            CloseHandle(child.Process);
            GC.KeepAlive(watcher);
        }
    }
}
'@

foreach ($case in @('focus', 'blocked')) {
  $library = Join-Path $Scratch $case
  $locks = Join-Path $library 'locks'
  $inbox = Join-Path $library 'run\requests'
  [IO.Directory]::CreateDirectory($locks) | Out-Null
  [IO.File]::Create((Join-Path $library 'catalog.sqlite')).Dispose()
  if ($case -eq 'focus') {
    [IO.Directory]::CreateDirectory($inbox) | Out-Null
  } else {
    [IO.Directory]::CreateDirectory((Split-Path $inbox)) | Out-Null
    [IO.File]::WriteAllText($inbox, 'blocked inbox')
  }
  $env:ASSETWEAVE_DATA_DIR = $library
  $lock = [IO.File]::Open((Join-Path $locks 'app.lock'), 'OpenOrCreate', 'ReadWrite', 'ReadWrite')
  try {
    $lock.Lock(0, 1)
    $expected = if ($case -eq 'focus') { 0 } else { 1 }
    [ContenderWindowWatch]::Check($Executable, $Scratch, $expected)
    if ($case -eq 'focus') {
      $requests = @([IO.Directory]::GetFiles($inbox, '*.json'))
      if ($requests.Count -ne 1 -or [IO.File]::ReadAllText($requests[0]) -ne '{"action":"focus"}') {
        throw 'Expected one published focus request.'
      }
      Write-Output 'Focus contender does not show a window'
    } else {
      if ([IO.File]::ReadAllText($inbox) -ne 'blocked inbox') { throw 'The blocked inbox was changed.' }
      Write-Output 'Delivery failure contender does not show a window'
    }
  } finally {
    $lock.Dispose()
  }
}
