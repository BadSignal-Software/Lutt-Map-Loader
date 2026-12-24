//! A campaign process only launches a new, low-integrity game. Never swap or
//! back up saves, even temporarily. Save files are per map.
use crate::library::regular;
use anyhow::{bail, ensure, Context, Result};
use std::{
    env, fs, io,
    mem::size_of,
    os::windows::{
        fs::OpenOptionsExt,
        io::{AsRawHandle, FromRawHandle, OwnedHandle},
    },
    path::{Path, PathBuf},
    ptr::{null, null_mut},
};
use windows_sys::Win32::{
    Foundation::{ERROR_INVALID_PARAMETER, HANDLE, WAIT_OBJECT_0, WAIT_TIMEOUT},
    Security::*,
    System::Threading::*,
};

const GAME: &str = "LightUpTheTown-Win64-Shipping.exe";
fn checked(ok: i32) -> io::Result<()> {
    if ok == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}
fn token(rights: u32) -> Result<OwnedHandle> {
    unsafe {
        let mut h = null_mut();
        checked(OpenProcessToken(GetCurrentProcess(), rights, &mut h))?;
        Ok(OwnedHandle::from_raw_handle(h))
    }
}
fn is_low(h: HANDLE) -> Result<bool> {
    unsafe {
        // Aligned buffer holds TOKEN_MANDATORY_LABEL and its SID.
        let mut buf = [0usize; 32];
        let mut size = 0;
        checked(GetTokenInformation(
            h,
            TokenIntegrityLevel,
            buf.as_mut_ptr().cast(),
            size_of_val(&buf) as u32,
            &mut size,
        ))?;
        let label = &*buf.as_ptr().cast::<TOKEN_MANDATORY_LABEL>();
        Ok(IsWellKnownSid(label.Label.Sid, WinLowLabelSid) != 0)
    }
}
fn restricted() -> Result<OwnedHandle> {
    let parent =
        token(TOKEN_DUPLICATE | TOKEN_QUERY | TOKEN_ASSIGN_PRIMARY | TOKEN_ADJUST_DEFAULT)?;
    ensure!(!is_low(parent.as_raw_handle())?, "Nested launch denied");
    unsafe {
        let mut h = null_mut();
        checked(CreateRestrictedToken(
            parent.as_raw_handle(),
            DISABLE_MAX_PRIVILEGE,
            0,
            null(),
            0,
            null(),
            0,
            null(),
            &mut h,
        ))?;
        let child = OwnedHandle::from_raw_handle(h);
        let mut sid = [0usize; 12];
        let mut len = size_of_val(&sid) as u32;
        checked(CreateWellKnownSid(
            WinLowLabelSid,
            null_mut(),
            sid.as_mut_ptr().cast(),
            &mut len,
        ))?;
        let label = TOKEN_MANDATORY_LABEL {
            Label: SID_AND_ATTRIBUTES {
                Sid: sid.as_mut_ptr().cast(),
                Attributes: 0x20, /* SE_GROUP_INTEGRITY */
            },
        };
        checked(SetTokenInformation(
            h,
            TokenIntegrityLevel,
            (&label as *const TOKEN_MANDATORY_LABEL).cast(),
            size_of::<TOKEN_MANDATORY_LABEL>() as u32 + len,
        ))?;
        ensure!(is_low(h)?, "Low integrity unavailable");
        Ok(child)
    }
}
fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}
fn profile(root: &Path, id: &str) -> PathBuf {
    root.join("maps/Profiles").join(id)
}
fn validate_tree(p: &Path) -> Result<()> {
    let mut dirs = vec![p.to_owned()];
    while let Some(dir) = dirs.pop() {
        ensure!(
            regular(&dir, true)?,
            "Unexpected profile directory or junction"
        );
        for item in fs::read_dir(dir)? {
            let item = item?;
            let t = item.file_type()?;
            if t.is_dir() {
                dirs.push(item.path());
            } else {
                use std::os::windows::fs::MetadataExt;
                ensure!(
                    t.is_file() && item.metadata()?.file_attributes() & 0x400 == 0,
                    "Unexpected profile link"
                );
            }
        }
    }
    Ok(())
}
fn prepare(p: &Path) -> Result<()> {
    let profiles = p.parent().context("Missing profile root")?;
    if !profiles.try_exists()? {
        fs::create_dir(profiles)?
    }
    ensure!(regular(profiles, true)?, "Invalid Profiles directory");
    if !p.try_exists()? {
        // Apply a low-integrity label at creation only. Never change the ACL
        // or integrity of an existing folder, including the parent.
        unsafe {
            use windows_sys::Win32::{
                Foundation::LocalFree, Security::Authorization::*,
                Storage::FileSystem::CreateDirectoryW,
            };
            let name = wide(p.to_str().context("Invalid directory")?);
            let mut descriptor = null_mut();
            checked(ConvertStringSecurityDescriptorToSecurityDescriptorW(
                wide("S:(ML;OICI;NW;;;LW)").as_ptr(),
                SDDL_REVISION_1,
                &mut descriptor,
                null_mut(),
            ))?;
            let attr = SECURITY_ATTRIBUTES {
                nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
                lpSecurityDescriptor: descriptor,
                bInheritHandle: 0,
            };
            let result = checked(CreateDirectoryW(name.as_ptr(), &attr));
            LocalFree(descriptor);
            result.context("Cannot create private profile")?;
        }
    }
    validate_tree(p)
}
fn mode(profile: &Path) -> Result<&'static str> {
    let dir = profile.join("Saved/SaveGames");
    if !dir.try_exists()? {
        return Ok("new");
    }
    let (mut any, mut master, mut user) = (false, false, false);
    for entry in fs::read_dir(&dir)? {
        let item = entry?;
        let name = item.file_name().to_string_lossy().to_ascii_lowercase();
        if name.ends_with(".sav") {
            ensure!(
                item.metadata()?.is_file() && item.metadata()?.len() > 0,
                "Empty custom save. Check this profile."
            );
            any = true;
            master |= name == "mastersavedata.sav";
            user |= name.starts_with("user_");
        }
    }
    if !any {
        return Ok("new");
    }
    ensure!(
        master && user,
        "Incomplete custom save. Refusing to overwrite."
    );
    Ok("resume")
}
fn child_env(dir: &str, id: &str, mode: &str, launch: &str, runtime: &str) -> Vec<u16> {
    let mut vars: Vec<_> = env::vars_os()
        .filter_map(|(k, v)| {
            let key = k.to_str()?.to_uppercase();
            if key.starts_with("STEAM")
                || key.starts_with("LUTT_")
                || matches!(
                    key.as_str(),
                    "LOCALAPPDATA" | "APPDATA" | "TEMP" | "TMP" | "USERPROFILE"
                )
            {
                return None;
            }
            Some(format!("{}={}", k.to_str()?, v.to_str()?))
        })
        .collect();
    for k in ["LOCALAPPDATA", "APPDATA", "USERPROFILE", "TEMP", "TMP"] {
        vars.push(format!("{k}={dir}"))
    }
    vars.extend([
        format!("LUTT_CUSTOM_MODE={mode}"),
        format!("LUTT_CUSTOM_RUNTIME={runtime}"),
        format!("LUTT_CUSTOM_RUN={launch}"),
        format!("LUTT_CUSTOM_ID={id}"),
        format!("LUTT_CUSTOM_DIR={dir}"),
    ]);
    vars.sort_by_key(|s| s.to_uppercase());
    vars.into_iter().flat_map(|s| wide(&s)).chain([0]).collect()
}
fn spawn_low(
    h: HANDLE,
    root: &Path,
    exe: &Path,
    args: &str,
    vars: &[u16],
) -> Result<(OwnedHandle, u32)> {
    let name = exe.to_str().context("Invalid executable path")?;
    let mut cmd = wide(&format!("\"{name}\" {args}"));
    let cwd = wide(root.to_str().context("Invalid working directory")?);
    unsafe {
        let mut pi = PROCESS_INFORMATION::default();
        let si = STARTUPINFOW {
            cb: size_of::<STARTUPINFOW>() as u32,
            ..Default::default()
        };
        // No inherited handles (including the parent Lua pipe), no normal-token retry.
        checked(CreateProcessAsUserW(
            h,
            wide(name).as_ptr(),
            cmd.as_mut_ptr(),
            null(),
            null(),
            0,
            CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW,
            vars.as_ptr().cast(),
            cwd.as_ptr(),
            &si,
            &mut pi,
        ))?;
        drop(OwnedHandle::from_raw_handle(pi.hThread));
        Ok((OwnedHandle::from_raw_handle(pi.hProcess), pi.dwProcessId))
    }
}
pub fn verify(root: &Path, id: &str) -> Result<()> {
    ensure!(
        is_low(token(TOKEN_QUERY)?.as_raw_handle())?,
        "Custom play requires low integrity"
    );
    let p = profile(root, id);
    ensure!(
        env::var("LUTT_CUSTOM_ID")? == id
            && env::var_os("LUTT_CUSTOM_DIR").as_deref() == Some(p.as_os_str()),
        "Profile mismatch"
    );
    ensure!(
        regular(p.parent().unwrap(), true)?,
        "Invalid Profiles directory"
    );
    validate_tree(&p)
}
pub fn probe(root: &Path, id: &str) -> Result<()> {
    verify(root, id)?;
    let p = profile(root, id);
    let opts = || {
        let mut o = fs::OpenOptions::new();
        o.write(true).create_new(true);
        o
    };
    // A negative control on a normal sibling. Never probe the actual campaign.
    let name = format!("probe-{}.tmp", std::process::id());
    match opts().open(p.parent().unwrap().join(&name)) {
        Err(e) if e.kind() == io::ErrorKind::PermissionDenied => {}
        _ => bail!("Normal directory is not protected"),
    }
    let test = p.join(name);
    drop(opts().open(&test)?);
    fs::remove_file(test)?;
    crate::play_runtime::probe(root)?;
    Ok(())
}
fn running(pid: u32) -> Result<bool> {
    unsafe {
        let h = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
        if h.is_null() {
            let e = io::Error::last_os_error();
            if e.raw_os_error() == Some(ERROR_INVALID_PARAMETER as i32) {
                return Ok(false);
            }
            return Err(e.into());
        }
        let process = OwnedHandle::from_raw_handle(h);
        match WaitForSingleObject(process.as_raw_handle(), 0) {
            WAIT_OBJECT_0 => Ok(false),
            WAIT_TIMEOUT => Ok(true),
            _ => bail!("Could not check existing session"),
        }
    }
}
pub fn launch(root: &Path, id: &str) -> Result<String> {
    let game = root.join(GAME);
    ensure!(
        game.is_file()
            && root
                .join("ue4ss/Mods/LuttMaps/Scripts/runtime.lua")
                .is_file()
            && root
                .join("ue4ss/Mods/LuttMaps/Scripts/session.lua")
                .is_file()
            && root.join("lutt_loader.dll").is_file(),
        "Install the complete mod before playing"
    );
    let child = restricted().context("Cannot create restricted token")?;
    let p = profile(root, id);
    let dir = p.to_str().context("Invalid profile path")?;
    ensure!(
        dir.is_ascii() && !dir.contains(['"', '%', '!', '^', '&', '|', '<', '>']),
        "Unsupported profile path"
    );
    prepare(&p)?;
    let lock = p.parent().unwrap().join("session.pid");
    if lock.try_exists()? {
        ensure!(regular(&lock, false)?, "Invalid lock file")
    }
    let mut file = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .share_mode(0)
        .open(lock)?;
    use std::io::{Read, Seek, Write};
    let mut previous = String::new();
    file.read_to_string(&mut previous)?;
    if !previous.is_empty() {
        ensure!(
            !running(previous.parse()?)?,
            "A custom game is already open"
        )
    }
    let launch = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos()
        .to_string();
    let profile_mode = mode(&p)?;
    let runtime = crate::play_runtime::stage(root)?;
    let name = runtime
        .file_name()
        .and_then(|s| s.to_str())
        .context("No runtime name")?;
    let vars = child_env(dir, id, profile_mode, &launch, name);
    let (test, _) = spawn_low(
        child.as_raw_handle(),
        root,
        &env::current_exe()?,
        &format!("--disable-ue4ss probe {id}"),
        &vars,
    )?;
    let mut code = 1;
    unsafe {
        ensure!(
            WaitForSingleObject(test.as_raw_handle(), 5000) == WAIT_OBJECT_0,
            "Profile check timed out"
        );
        checked(GetExitCodeProcess(test.as_raw_handle(), &mut code))?;
    }
    ensure!(code == 0, "Profile write isolation check failed");
    let args = format!("-UserDir=\"{dir}\" -SaveToUserDir -NoSteam -NoSplash -windowed -LuttCustom={id} --ue4ss-path \"{}\"",runtime.join("UE4SS.dll").display());
    let (_process, pid) = spawn_low(child.as_raw_handle(), root, &game, &args, &vars)?;
    file.rewind()?;
    file.set_len(0)?;
    write!(file, "{pid}")?;
    Ok(launch)
}
