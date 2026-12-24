use anyhow::{ensure, Context, Result};
use sha2::{Digest, Sha256};
use std::{
    fs,
    os::windows::{fs::MetadataExt, process::CommandExt},
    path::Path,
    process::Command,
};

pub(crate) fn regular(path: &Path, dir: bool) -> Result<bool> {
    let m = path.symlink_metadata()?;
    Ok(m.file_attributes() & 0x400 == 0
        && if dir {
            m.is_dir()
        } else {
            m.is_file() && m.len() <= luttmap::MAX_SIZE as u64
        })
}
pub fn command(root: &Path, args: &[String]) -> Result<()> {
    let listing = matches!(args,[s] if s=="list");
    ensure!(
        listing
            || matches!(args,[s,id] if matches!(s.as_str(),"show"|"trash"|"play"|"plan"|"probe")&&id.len()==64&&id.bytes().all(|b|b.is_ascii_hexdigit())),
        "Invalid library command"
    );
    let folder = root.join("maps");
    if listing && !folder.exists() {
        println!("END");
        return Ok(());
    }
    ensure!(regular(&folder, true)?, "Invalid maps directory");
    for item in fs::read_dir(&folder)? {
        let path = item?.path();
        if !path
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("luttmap"))
            || !regular(&path, false).unwrap_or(false)
        {
            continue;
        }
        let Ok(data) = fs::read(&path) else { continue };
        let Ok(map) = luttmap::decode(&data) else {
            continue;
        };
        let mut hash = Sha256::new();
        hash.update(
            path.file_name()
                .context("Missing filename")?
                .as_encoded_bytes(),
        );
        hash.update([0]);
        hash.update(&data);
        let id = format!("{:x}", hash.finalize());
        if listing {
            println!(
                "{} {} {} {} {}",
                id,
                map.environment.level,
                map.environment.anchor,
                map.actors.len(),
                map.meta.name
            );
        } else if args[1] == id {
            match args[0].as_str() {
                "play" => {
                    let launch = crate::session::launch(root, &id)?;
                    println!("RUN {launch}");
                    println!("OK");
                    return Ok(());
                }
                "probe" => return crate::session::probe(root, &id),
                "plan" => {
                    crate::session::verify(root, &id)?;
                    return crate::read_plan(root, Some(&data));
                }
                _ => {}
            }
            if args[0] == "trash" {
                let trash = folder.join("Trash");
                if !trash.exists() {
                    fs::create_dir(&trash)?;
                }
                ensure!(regular(&trash, true)?, "Invalid Trash directory");
                let stamp = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)?
                    .as_nanos();
                let dest = trash.join(format!("{id}-{stamp}.luttmap"));
                ensure!(!dest.exists(), "Already removed");
                fs::rename(path, dest)?;
            } else {
                let windows = std::env::var_os("SystemRoot").context("Windows path unavailable")?;
                Command::new(Path::new(&windows).join("explorer.exe"))
                    .raw_arg(format!("/select,\"{}\"", path.display()))
                    .spawn()?;
            }
            println!("OK");
            return Ok(());
        }
    }
    ensure!(listing, "Map changed or missing. Refresh the list.");
    println!("END");
    Ok(())
}
