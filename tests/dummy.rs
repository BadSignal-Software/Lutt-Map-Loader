// This test executable acts as the game only inside target/isolated-*/Win64.
use std::{env, fs, path::PathBuf, process::Command};
fn main() {
    let root = env::current_dir().unwrap();
    let id = env::var("LUTT_CUSTOM_ID").unwrap();
    let profile = PathBuf::from(env::var("LUTT_CUSTOM_DIR").unwrap());
    let result = std::panic::catch_unwind(|| {
        assert_eq!(profile, root.join("maps/Profiles").join(&id));
        assert!(env::args().any(|s| s == format!("-UserDir={}", profile.display())));
        assert_eq!(env::var_os("LOCALAPPDATA").unwrap(), profile);
        let runtime = root.join(env::var("LUTT_CUSTOM_RUNTIME").unwrap());
        let args: Vec<_> = env::args().collect();
        assert!(args
            .windows(2)
            .any(|v| v[0] == "--ue4ss-path" && PathBuf::from(&v[1]) == runtime.join("UE4SS.dll")));
        fs::write(runtime.join("UE4SS.log"), "child log").unwrap();
        assert!(fs::write(runtime.join("UE4SS.dll"), "oops").is_err());
        assert!(fs::write(root.join("ue4ss/UE4SS.log"), "oops").is_err());
        let normal = root.join("MockCampaign");
        assert!(fs::write(normal.join("existing.sav"), "oops").is_err());
        assert!(fs::write(normal.join("new.sav"), "oops").is_err());
        assert!(fs::remove_file(normal.join("existing.sav")).is_err());
        let output = Command::new(root.join("lutt-bridge.exe"))
            .args(["plan", &id])
            .output()
            .unwrap();
        assert!(output.status.success(), "{:?}", output);
        let saves = profile.join("Saved/SaveGames");
        fs::create_dir_all(&saves).unwrap();
        let slot = saves.join("MasterSaveData.sav");
        let resumed = slot.exists();
        assert_eq!(
            env::var("LUTT_CUSTOM_MODE").unwrap(),
            if resumed { "resume" } else { "new" }
        );
        fs::write(saves.join("user_0.sav"), &id).unwrap();
        if resumed {
            assert_eq!(fs::read_to_string(&slot).unwrap(), id);
        }
        fs::write(slot, &id).unwrap();
        format!("{resumed} {}", String::from_utf8(output.stdout).unwrap())
    });
    fs::write(
        profile.join("result.txt"),
        result.unwrap_or("FAILED".into()),
    )
    .unwrap();
}
