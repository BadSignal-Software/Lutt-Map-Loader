//! The game and the custom window must not compete for the same UE4SS.log.
//! Use the UE4SS proxy's --ue4ss-path option with a local, versioned copy.
//! Only the log file needs low-integrity write access. Never relabel the
//! user's normal UE4SS files, executables, mod scripts or save directories.
use crate::library::regular;
use anyhow::{ensure, Context, Result};
use sha2::{Digest, Sha256};
use std::{
    env, fs,
    io::Write,
    os::windows::fs::MetadataExt,
    path::{Path, PathBuf},
};

fn create_log(path: &Path) -> Result<()> {
    use std::{io, mem::size_of, ptr::null_mut};
    use windows_sys::Win32::{
        Foundation::{CloseHandle, LocalFree, GENERIC_WRITE, INVALID_HANDLE_VALUE},
        Security::{Authorization::*, SECURITY_ATTRIBUTES},
        Storage::FileSystem::{
            CreateFileW, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, FILE_SHARE_READ, FILE_SHARE_WRITE,
        },
    };
    let wide = |s: &str| s.encode_utf16().chain([0]).collect::<Vec<_>>();
    let name = wide(path.to_str().context("Invalid log path")?);
    unsafe {
        let mut descriptor = null_mut();
        if ConvertStringSecurityDescriptorToSecurityDescriptorW(
            wide("S:(ML;;NW;;;LW)").as_ptr(),
            SDDL_REVISION_1,
            &mut descriptor,
            null_mut(),
        ) == 0
        {
            return Err(io::Error::last_os_error().into());
        }
        let attr = SECURITY_ATTRIBUTES {
            nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: descriptor,
            bInheritHandle: 0,
        };
        let handle = CreateFileW(
            name.as_ptr(),
            GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            &attr,
            CREATE_NEW,
            FILE_ATTRIBUTE_NORMAL,
            null_mut(),
        );
        let error = io::Error::last_os_error();
        LocalFree(descriptor);
        if handle == INVALID_HANDLE_VALUE {
            return Err(error.into());
        }
        CloseHandle(handle);
    }
    Ok(())
}
fn plain(path: &Path) -> Result<()> {
    let m = path.symlink_metadata()?;
    ensure!(
        m.is_file() && m.file_attributes() & 0x400 == 0,
        "Invalid runtime file"
    );
    Ok(())
}
fn settings(bytes: &[u8]) -> Result<Vec<u8>> {
    let mut output = String::new();
    let mut overrides = false;
    for line in std::str::from_utf8(bytes)?
        .trim_start_matches('\u{feff}')
        .lines()
    {
        // UE4SS rejects empty sections, even if they contain comments.
        // Reset the private runtime to its own defaults, leaving real keys
        // in the section even when the source only had +ModsFolderPaths.
        if line.trim_start().starts_with('[') {
            overrides = line.trim().eq_ignore_ascii_case("[Overrides]");
            if overrides {
                output.push_str("[Overrides]\r\nModsFolderPath =\r\nControllingModsTxt =\r\n");
                continue;
            }
        }
        if overrides {
            continue;
        }
        if let Some((key, _)) = line.split_once('=') {
            match key
                .trim()
                .trim_start_matches(['+', '-'])
                .to_ascii_lowercase()
                .as_str()
            {
                "modsfolderpath" | "modsfolderpaths" | "controllingmodstxt" => continue,
                "outputpath" => {
                    output.push_str("OutputPath =\r\n");
                    continue;
                }
                "usecache"
                | "enablehotreloadsystem"
                | "enableautoreloadingluamods"
                | "consoleenabled"
                | "guiconsoleenabled" => {
                    output.push_str(key.trim());
                    output.push_str(" = 0\r\n");
                    continue;
                }
                _ => {}
            }
        }
        output.push_str(line);
        output.push_str("\r\n");
    }
    Ok(output.into_bytes())
}

pub fn stage(root: &Path) -> Result<PathBuf> {
    let source = root.join("ue4ss");
    let mut files = vec![("Mods/mods.txt", b"LuttMaps : 1\r\n".to_vec())];
    for name in [
        "UE4SS.dll",
        "UE4SS-settings.ini",
        "Mods/shared/UEHelpers/UEHelpers.lua",
        "Mods/LuttMaps/Scripts/main.lua",
        "Mods/LuttMaps/Scripts/session.lua",
        "Mods/LuttMaps/Scripts/runtime.lua",
    ] {
        let path = source.join(name);
        plain(&path).with_context(|| format!("Missing UE4SS component {name}"))?;
        let mut bytes = fs::read(path)?;
        if name == "UE4SS-settings.ini" {
            bytes = settings(&bytes)?
        }
        files.push((name, bytes));
    }
    let mut hash = Sha256::new();
    for (name, data) in &files {
        hash.update(name.as_bytes());
        hash.update((data.len() as u64).to_le_bytes());
        hash.update(data);
    }
    let key = format!("{:x}", hash.finalize());
    let dest = root.join(format!("LuttPlay-{}", &key[..16]));
    for dir in [
        "",
        "Mods",
        "Mods/shared",
        "Mods/shared/UEHelpers",
        "Mods/LuttMaps",
        "Mods/LuttMaps/Scripts",
    ] {
        let path = dest.join(dir);
        if !path.try_exists()? {
            fs::create_dir(&path)?
        }
        ensure!(regular(&path, true)?, "Unexpected runtime directory link")
    }
    for (name, data) in files {
        let path = dest.join(name);
        if !path.try_exists()? {
            fs::File::create_new(&path)?.write_all(&data)?;
        }
        plain(&path)?;
        ensure!(
            fs::read(path)? == data,
            "Private runtime file changed: {name}"
        );
    }
    let log = dest.join("UE4SS.log");
    if !log.try_exists()? {
        create_log(&log)?
    }
    plain(&log)?;
    Ok(dest)
}

pub fn probe(root: &Path) -> Result<()> {
    let name = env::var("LUTT_CUSTOM_RUNTIME")?;
    let key = name
        .strip_prefix("LuttPlay-")
        .context("Missing private runtime")?;
    ensure!(
        key.len() == 16 && key.bytes().all(|b| b.is_ascii_hexdigit()),
        "Invalid runtime ID"
    );
    let dir = root.join(name);
    ensure!(regular(&dir, true)?, "Invalid runtime");
    let log = dir.join("UE4SS.log");
    plain(&log)?;
    fs::OpenOptions::new()
        .write(true)
        .open(log)
        .context("Cannot write private UE4SS log")?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn private_settings_keep_nonempty_sections_without_external_mods() {
        for keys in [
            "ModsFolderPath =\nControllingModsTxt =",
            "; No override",
            " +ModsFolderPaths = external\n-ModsFolderPaths = other",
        ] {
            let input=format!("[Overrides]\n{keys}\n[General]\nUseCache = 1\n[UHTHeaderGenerator]\nOutputPath = shared\n");
            let private = settings(input.as_bytes()).unwrap();
            assert_eq!(String::from_utf8(private).unwrap(),
                "[Overrides]\r\nModsFolderPath =\r\nControllingModsTxt =\r\n[General]\r\nUseCache = 0\r\n[UHTHeaderGenerator]\r\nOutputPath =\r\n");
        }
    }
}
