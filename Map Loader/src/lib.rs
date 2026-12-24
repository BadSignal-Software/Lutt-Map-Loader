use anyhow::{Context, Result};
use std::{fmt::Write, panic::catch_unwind};

fn plan() -> Result<String> {
    let exe = std::env::current_exe()?;
    let map = luttmap::load(
        &exe.parent()
            .context("Missing host directory")?
            .join("maps/active.luttmap"),
    )?;
    render(map)
}
fn render(map: luttmap::Map) -> Result<String> {
    let env = &map.environment;
    let mut out = format!(
        "OK2 {} {} {} {}",
        env.preset,
        env.anchor,
        env.level,
        map.edit_count()
    );
    if let Some([x, y, z]) = map.spawn {
        write!(out, " START {x} {y} {z}")?;
    }
    out.push('\n');
    if let Some(sky) = env.sky {
        out.push_str("SKY");
        for n in sky {
            write!(out, " {n}")?;
        }
        out.push('\n');
    } else {
        out.push_str("DEFAULT\n");
    }
    if let Some(ground) = &map.landscape {
        render_landscape(ground, &mut out)?;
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

// Match Landscape.Tile in Studio. Tilt about the top centre so the sample height
// remains fixed. Extend the sides to cover the horizontal footprint on slopes.
fn render_landscape(l: &luttmap::Landscape, out: &mut String) -> Result<()> {
    const N: i32 = luttmap::SIDE as i32;
    let size = f64::from(l.size);
    let height =
        |x: i32, y: i32| f64::from(l.heights[(x.clamp(0, N - 1) + N * y.clamp(0, N - 1)) as usize]);
    let slope = |delta: f64| (delta / (2. * size)).clamp(-0.65, 0.65);
    for i in 0..luttmap::CELLS {
        let (x, y) = (i as i32 % N, i as i32 / N);
        let p = slope(height(x + 1, y) - height(x - 1, y)).atan();
        let r = -(slope(height(x, y + 1) - height(x, y - 1)) * p.cos()).atan();
        let half = size * 0.4;
        let px = f64::from(l.origin[0] + (x - N / 2) * l.size) + half * p.sin() * r.cos();
        let py = f64::from(l.origin[1] + (y - N / 2) * l.size) - half * r.sin();
        let pz = f64::from(l.origin[2]) + height(x, y) - half * p.cos() * r.cos();
        let sx = size * (1. + (p.sin() * r.tan()).abs()) / p.cos() / 100.;
        let sy = size / r.cos() / 100.;
        let material = if l.snow[i] { "Snow" } else { &l.paint[i] };
        writeln!(out, "spawn mesh - /Engine/BasicShapes/Cube.Cube {px:.4} {py:.4} {pz:.4} {:.5} 0 {:.5} {sx:.6} {sy:.6} {:.6} 1 0 {material}", p.to_degrees(), r.to_degrees(), size * 0.008)?;
    }
    Ok(())
}

/// Returns the plan length or the negated error length. Zero indicates missing output storage.
/// # Safety
/// The caller must supply writable storage for capacity bytes.
#[no_mangle]
pub unsafe extern "C" fn lutt_read_active(out: *mut u8, capacity: usize) -> i32 {
    reply(out, capacity, plan)
}

/// Validate the exact selected bytes. Never consult active.luttmap for a session.
/// # Safety
/// The input and output must point to disjoint readable and writable ranges of the given sizes.
#[no_mangle]
pub unsafe extern "C" fn lutt_read_selected(
    data: *const u8,
    len: usize,
    out: *mut u8,
    capacity: usize,
) -> i32 {
    if data.is_null() || len > luttmap::MAX_SIZE {
        return 0;
    }
    reply(out, capacity, || {
        render(luttmap::decode(unsafe {
            std::slice::from_raw_parts(data, len)
        })?)
    })
}

unsafe fn reply(
    out: *mut u8,
    capacity: usize,
    f: impl FnOnce() -> Result<String> + std::panic::UnwindSafe,
) -> i32 {
    if out.is_null() {
        return 0;
    }
    let (sign, text) = match catch_unwind(f) {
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
