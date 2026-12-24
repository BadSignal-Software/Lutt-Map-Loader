use anyhow::{ensure, Context, Result};
use std::io::{self, Write};

mod library;
mod play_runtime;
mod session;
fn run() -> Result<()> {
    let exe = std::env::current_exe()?;
    // The installed UE4SS proxy also sees sibling utility processes.
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    if args.first().is_some_and(|s| s == "--disable-ue4ss") {
        args.remove(0);
    }
    if !args.is_empty() {
        return library::command(exe.parent().context("Missing host directory")?, &args);
    }
    read_plan(exe.parent().context("No Win64 directory")?, None)
}
fn read_plan(root: &std::path::Path, data: Option<&[u8]>) -> Result<()> {
    let dll = root.join("lutt_loader.dll");
    let mut output = vec![0u8; 8 * 1024 * 1024];
    // Resolve this install's sibling DLL. Do not search PATH for the verifier.
    let n = unsafe {
        let lib = libloading::Library::new(dll)?;
        if let Some(bytes) = data {
            let parse: libloading::Symbol<
                unsafe extern "C" fn(*const u8, usize, *mut u8, usize) -> i32,
            > = lib.get(b"lutt_read_selected\0")?;
            parse(
                bytes.as_ptr(),
                bytes.len(),
                output.as_mut_ptr(),
                output.len(),
            )
        } else {
            let read: libloading::Symbol<unsafe extern "C" fn(*mut u8, usize) -> i32> =
                lib.get(b"lutt_read_active\0")?;
            read(output.as_mut_ptr(), output.len())
        }
    };
    ensure!(
        n != 0 && n.unsigned_abs() as usize <= output.len(),
        "Invalid DLL response"
    );
    if n < 0 {
        anyhow::bail!(
            "{}",
            String::from_utf8_lossy(&output[..(-n) as usize])
                .trim_start_matches("ERROR ")
                .trim_end()
        )
    }
    io::stdout().write_all(&output[..n as usize])?;
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        println!("ERROR {e:#}");
        std::process::exit(1)
    }
}
