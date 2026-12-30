use anyhow::{Result, bail, ensure};
use windows_sys::Win32::{
    Foundation::*,
    System::{Diagnostics::ToolHelp::*, Threading::*},
};
pub fn wait_for_exit(pid: Option<u32>) -> Result<()> {
    // A game that already exited may no longer have a PID. Check for
    // another running copy as well before opening a transaction.
    unsafe {
        if let Some(pid) = pid {
            let handle = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
            if handle.is_null() {
                ensure!(
                    GetLastError() == ERROR_INVALID_PARAMETER,
                    "cannot wait for the game"
                );
            } else {
                let status = WaitForSingleObject(handle, INFINITE);
                CloseHandle(handle);
                ensure!(status == WAIT_OBJECT_0, "failed to wait for the game");
            }
        }
        let list = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        ensure!(
            list != INVALID_HANDLE_VALUE,
            "cannot check running processes"
        );
        let mut entry: PROCESSENTRY32W = std::mem::zeroed();
        entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;
        let mut found = Process32FirstW(list, &mut entry);
        while found != 0 {
            let name = entry
                .szExeFile
                .split(|&c| c == 0)
                .next()
                .unwrap_or_default();
            if String::from_utf16_lossy(name).eq_ignore_ascii_case("insurgency.exe") {
                CloseHandle(list);
                bail!("Close Insurgency and run InsFix again.");
            }
            found = Process32NextW(list, &mut entry);
        }
        let code = GetLastError();
        CloseHandle(list);
        ensure!(code == ERROR_NO_MORE_FILES, "cannot check game state");
    }
    Ok(())
}
