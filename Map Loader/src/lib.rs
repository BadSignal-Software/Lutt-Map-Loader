use anyhow::{Context, Result};
use std::{fmt::Write, panic::catch_unwind};

fn plan() -> Result<String> {
    let exe = std::env::current_exe()?;
    let map = luttmap::load(
        &exe.parent()
            .context("Missing host directory")?
            .join("maps/active.luttmap"),
    )?;
    let env = map.environment;
    let mut out = format!(
        "OK2 {} {} {} {}\n",
        env.preset,
        env.anchor,
        env.level,
        map.actors.len()
    );
    if let Some(sky) = env.sky {
        out.push_str("SKY");
        for n in sky {
            write!(out, " {n}")?;
        }
        out.push('\n');
    } else {
        out.push_str("DEFAULT\n");
    }
    for a in map.actors {
        let kind = if luttmap::mesh(&a.asset) {
            "mesh"
        } else {
            "actor"
        };
        let action = if a.remove {
            "remove"
        } else if a.target.is_some() {
            "edit"
        } else {
            "spawn"
        };
        write!(
            out,
            "{action} {kind} {} {}",
            a.target.as_deref().unwrap_or("-"),
            a.asset
        )?;
        for v in a.pos.into_iter().chain(a.rot) {
            write!(out, " {v}")?;
        }
        for v in a.scale {
            write!(out, " {v}")?;
        }
        writeln!(
            out,
            " {} {}",
            a.properties.collision as u8, a.properties.hidden as u8
        )?;
    }
    Ok(out)
}

/// Returns the plan length or the negated error length. Zero indicates missing output storage.
/// # Safety
/// The caller must supply writable storage for capacity bytes.
#[no_mangle]
pub unsafe extern "C" fn lutt_read_active(out: *mut u8, capacity: usize) -> i32 {
    if out.is_null() {
        return 0;
    }
    let (sign, text) = match catch_unwind(plan) {
        Ok(Ok(text)) => (1, text),
        Ok(Err(e)) => (-1, format!("ERROR {e:#}\n")),
        Err(_) => (-1, "ERROR Map reader failed\n".to_owned()),
    };
    if text.len() > capacity || text.len() > i32::MAX as usize {
        return 0;
    }
    unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), out, text.len()) };
    sign * text.len() as i32
}
