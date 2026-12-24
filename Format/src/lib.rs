use anyhow::{ensure, Context, Result};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{collections::HashSet, fs::File, io::Read, path::Path};

pub const MAX_SIZE: usize = 8 * 1024 * 1024 + 48;
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Map {
    pub meta: Meta,
    pub environment: Environment,
    pub actors: Vec<Actor>,
    pub landscape: Option<Landscape>,
    pub spawn: Option<[i32; 3]>,
}
pub const SIDE: usize = 25;
pub const CELLS: usize = SIDE * SIDE;
impl Map {
    pub fn edit_count(&self) -> usize {
        self.actors.len() + self.landscape.as_ref().map_or(0, |_| CELLS)
    }
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Landscape {
    pub origin: [i32; 3],
    pub size: i32,
    pub heights: Vec<i32>,
    pub paint: Vec<String>,
    pub snow: Vec<bool>,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Meta {
    pub name: String,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Environment {
    pub preset: String,
    pub anchor: String,
    pub level: String,
    pub sky: Option<[u16; 11]>,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Actor {
    pub asset: String,
    pub pos: [i32; 3],
    pub rot: [i32; 3],
    pub scale: [f64; 3],
    pub properties: Flags,
    pub target: Option<String>,
    pub remove: bool,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Flags {
    pub collision: bool,
    pub hidden: bool,
}

fn identifier(s: &str, max: usize) -> bool {
    !s.is_empty() && s.len() <= max && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}
pub fn mesh(path: &str) -> bool {
    if path == "/Engine/BasicShapes/Cube.Cube" {
        return true;
    }
    let Some((package, name)) = path.split_once('.') else {
        return false;
    };
    package.starts_with("/Game/")
        && !package.contains("//")
        && !name.is_empty()
        && !name.ends_with("_C")
        && package
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"/_-".contains(&c))
        && package.rsplit('/').next() == Some(name)
}
fn npc(path: &str) -> bool {
    let Some((package, class)) = path.split_once('.') else {
        return false;
    };
    identifier(class, 128)
        && class.starts_with("Character_")
        && class.len() > 12
        && class.ends_with("_C")
        && package == format!("/Game/AI/{}", &class[..class.len() - 2])
}
fn validate(map: &Map) -> Result<()> {
    let name = &map.meta.name;
    let env = &map.environment;
    ensure!(
        !name.trim().is_empty()
            && name.encode_utf16().count() <= 96
            && !name.chars().any(char::is_control),
        "Invalid title"
    );
    ensure!(
        identifier(&env.level, 80)
            && identifier(&env.preset, 128)
            && matches!(env.anchor.as_str(), "World" | "Player" | "Island"),
        "Invalid environment"
    );
    if let Some(s) = env.sky {
        ensure!(
            s[..9].iter().all(|n| *n <= 255) && s[9..].iter().all(|n| *n <= 10000),
            "Invalid sky"
        );
    }
    if let Some(start) = map.spawn {
        ensure!(
            start.iter().all(|v| v.unsigned_abs() <= 2_000_000),
            "Invalid spawn point"
        );
    }
    if let Some(l) = &map.landscape {
        ensure!(
            matches!(l.size, 200 | 400 | 800)
                && l.origin.iter().all(|v| v.unsigned_abs() <= 1_970_000)
                && l.heights.len() == CELLS
                && l.heights.iter().all(|v| v.unsigned_abs() <= 5000)
                && l.paint.len() == CELLS
                && l.paint
                    .iter()
                    .all(|p| matches!(p.as_str(), "Grass" | "Dirt" | "Road"))
                && l.snow.len() == CELLS,
            "Invalid landscape"
        );
        if env.anchor == "Island" {
            ensure!(
                l.origin == [0; 3]
                    && l.heights
                        .iter()
                        .enumerate()
                        .all(|(i, h)| (i % SIDE).abs_diff(SIDE / 2) > 1
                            || (i / SIDE).abs_diff(SIDE / 2) > 1
                            || *h == 0),
                "Island landing must be flat and centred"
            );
        }
    }
    ensure!(map.edit_count() <= 8192, "Too many edits");
    #[derive(Deserialize)]
    struct Entry {
        asset: String,
    }
    let allowed: Vec<Entry> = serde_json::from_str(include_str!("../palette.json"))?;
    let mut seen = HashSet::new();
    for a in &map.actors {
        let asset = &a.asset;
        let is_mesh = mesh(asset);
        ensure!(
            asset.len() <= 256
                && (is_mesh || npc(asset) || allowed.iter().any(|item| &item.asset == asset)),
            "Unrecognized mesh or actor"
        );
        if let Some(target) = &a.target {
            let class = if is_mesh {
                "StaticMeshActor"
            } else {
                asset.rsplit('.').next().unwrap_or_default()
            };
            ensure!(
                env.anchor == "World"
                    && env.level != "Current"
                    && target.len() <= 128
                    && seen.insert(target)
                    && target
                        .strip_prefix(&format!("{class}_"))
                        .is_some_and(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit())),
                "Invalid or duplicate level target"
            );
        } else {
            ensure!(!a.remove, "Removal needs a target");
        }
        ensure!(
            a.pos.iter().all(|n| n.unsigned_abs() <= 2_000_000)
                && a.rot.iter().all(|n| n.unsigned_abs() <= 360)
                && a.scale.iter().all(|n| (0.00001..=2000.).contains(&n.abs())),
            "Invalid transform"
        );
    }
    Ok(())
}
pub fn decode(bytes: &[u8]) -> Result<Map> {
    ensure!(
        bytes.len() >= 48 && bytes.len() <= MAX_SIZE,
        "Invalid file size"
    );
    ensure!(&bytes[..8] == b"LUTTMAP\0", "Invalid magic");
    ensure!(
        bytes[8..12] == 2u32.to_le_bytes(),
        "Unsupported version. Re-export with Studio v2"
    );
    let length = u32::from_le_bytes(bytes[12..16].try_into()?) as usize;
    ensure!(length == bytes.len() - 48, "Invalid length");
    let (body, hash) = bytes.split_at(16 + length);
    ensure!(Sha256::digest(body)[..] == *hash, "Checksum mismatch");
    let map: Map = serde_json::from_slice(&body[16..]).context("Invalid JSON")?;
    validate(&map)?;
    Ok(map)
}
pub fn load(path: &Path) -> Result<Map> {
    let mut bytes = vec![];
    File::open(path)
        .context("Cannot open maps/active.luttmap")?
        .take(MAX_SIZE as u64 + 1)
        .read_to_end(&mut bytes)?;
    decode(&bytes)
}
#[cfg(test)]
mod tests {
    use super::*;
    fn file(json: &str) -> Vec<u8> {
        let mut v = b"LUTTMAP\0".to_vec();
        v.extend(2u32.to_le_bytes());
        v.extend((json.len() as u32).to_le_bytes());
        v.extend(json.as_bytes());
        v.extend(Sha256::digest(&v));
        v
    }
    const VALID: &str = r#"{"meta":{"name":"Town"},"environment":{"preset":"Original","level":"Suburb02","anchor":"World"},"actors":[{"asset":"/Game/Rock.Rock","pos":[0,0,1],"rot":[0,0,0],"scale":[1,1,1],"properties":{"hidden":false,"collision":true},"target":"StaticMeshActor_5","remove":false}]}"#;
    #[test]
    fn round_trip() {
        let bytes = file(VALID);
        assert!(decode(&bytes).is_ok());
        for i in 0..bytes.len() {
            let mut b = bytes.clone();
            b[i] ^= 1;
            assert!(decode(&b).is_err());
            assert!(decode(&b[..i]).is_err());
        }
    }
    #[test]
    fn bad_input() {
        for bad in [
            VALID.replace("StaticMeshActor_5", "WorldSettings_0"),
            VALID.replace("Rock.Rock", "../Path.Path"),
            VALID.replace("Rock.Rock", "E.E_C"),
            VALID.replace("World", "Player"),
            VALID.replace("[1,1,1]", "[0,1,1]"),
            VALID.replace("Suburb02", "Town\\nfoo"),
        ] {
            assert!(decode(&file(&bad)).is_err())
        }
    }
}
