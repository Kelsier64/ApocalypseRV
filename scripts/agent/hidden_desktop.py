"""Run a program on an invisible Windows desktop so its windows never cover the screen or take focus."""

import ctypes
import os
import subprocess
from ctypes import wintypes

GENERIC_ALL = 0x10000000
CREATE_SUSPENDED = 0x4
STARTF_USESTDHANDLES = 0x100
HANDLE_FLAG_INHERIT = 0x1
JOB_EXTENDED_LIMIT_INFORMATION = 9
JOB_KILL_ON_CLOSE = 0x2000
WAIT_TIMEOUT = 0x102


class StartupInfo(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("reserved", wintypes.LPWSTR), ("desktop", wintypes.LPWSTR),
                ("title", wintypes.LPWSTR), ("x", wintypes.DWORD), ("y", wintypes.DWORD),
                ("x_size", wintypes.DWORD), ("y_size", wintypes.DWORD), ("x_chars", wintypes.DWORD),
                ("y_chars", wintypes.DWORD), ("fill", wintypes.DWORD), ("flags", wintypes.DWORD),
                ("show_window", wintypes.WORD), ("reserved2_size", wintypes.WORD), ("reserved2", ctypes.c_void_p),
                ("stdin", wintypes.HANDLE), ("stdout", wintypes.HANDLE), ("stderr", wintypes.HANDLE)]


class ProcessInformation(ctypes.Structure):
    _fields_ = [("process", wintypes.HANDLE), ("thread", wintypes.HANDLE),
                ("pid", wintypes.DWORD), ("tid", wintypes.DWORD)]


class JobLimits(ctypes.Structure):
    _fields_ = [("process_time", ctypes.c_int64), ("job_time", ctypes.c_int64), ("flags", wintypes.DWORD),
                ("min_working_set", ctypes.c_size_t), ("max_working_set", ctypes.c_size_t),
                ("active_processes", wintypes.DWORD), ("affinity", ctypes.c_size_t),
                ("priority", wintypes.DWORD), ("scheduling", wintypes.DWORD),
                ("io_counters", ctypes.c_uint64 * 6), ("memory", ctypes.c_size_t * 4)]


def call(command):
    """Like subprocess.call. The program dies with this process, since nobody could see or close its window.

    Other systems run it normally.
    """
    if os.name != "nt":
        return subprocess.call(command)
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

    def bind(library, name, result, *arguments):
        function = getattr(library, name)
        function.restype, function.argtypes = result, arguments

        def checked(*values):
            value = function(*values)
            if not value:
                raise ctypes.WinError(ctypes.get_last_error())
            return value
        return checked

    handle, dword, flag, pointer = wintypes.HANDLE, wintypes.DWORD, wintypes.BOOL, ctypes.c_void_p
    create_desktop = bind(user32, "CreateDesktopW", handle, wintypes.LPCWSTR, pointer, pointer, dword, dword, pointer)
    create_job = bind(kernel32, "CreateJobObjectW", handle, pointer, wintypes.LPCWSTR)
    set_job = bind(kernel32, "SetInformationJobObject", flag, handle, ctypes.c_int, pointer, dword)
    assign_job = bind(kernel32, "AssignProcessToJobObject", flag, handle, handle)
    create_process = bind(kernel32, "CreateProcessW", flag, wintypes.LPCWSTR, wintypes.LPWSTR, pointer, pointer,
                          flag, dword, pointer, wintypes.LPCWSTR, pointer, pointer)
    resume = bind(kernel32, "ResumeThread", dword, handle)
    exit_code = bind(kernel32, "GetExitCodeProcess", flag, handle, pointer)
    get_std = kernel32.GetStdHandle
    get_std.restype, get_std.argtypes = handle, [dword]
    kernel32.SetHandleInformation.argtypes = [handle, dword, dword]
    kernel32.WaitForSingleObject.argtypes = [handle, dword]
    kernel32.TerminateProcess.argtypes = [handle, wintypes.UINT]

    # These handles stay open until this process exits. Closing the job kills the program.
    create_desktop("ApocalypseRVHidden", None, None, 0, GENERIC_ALL, None)
    job = create_job(None, None)
    limits = JobLimits(flags=JOB_KILL_ON_CLOSE)
    set_job(job, JOB_EXTENDED_LIMIT_INFORMATION, ctypes.byref(limits), ctypes.sizeof(limits))

    startup = StartupInfo(desktop="ApocalypseRVHidden", flags=STARTF_USESTDHANDLES)
    startup.cb = ctypes.sizeof(startup)
    for name, number in (("stdin", -10), ("stdout", -11), ("stderr", -12)):
        stream = get_std(number & 0xFFFFFFFF)
        if stream:
            kernel32.SetHandleInformation(stream, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT)
        setattr(startup, name, stream)
    process = ProcessInformation()
    line = ctypes.create_unicode_buffer(subprocess.list2cmdline([str(part) for part in command]))
    create_process(None, line, None, None, True, CREATE_SUSPENDED, None, None,
                   ctypes.byref(startup), ctypes.byref(process))
    try:
        assign_job(job, process.process)
        resume(process.thread)
    except OSError:
        kernel32.TerminateProcess(process.process, 1)
        raise
    # Short waits let Python handle Ctrl+C.
    while kernel32.WaitForSingleObject(process.process, 200) == WAIT_TIMEOUT:
        pass
    code = dword()
    exit_code(process.process, ctypes.byref(code))
    return code.value
