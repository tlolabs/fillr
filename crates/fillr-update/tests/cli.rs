use std::{fs, process::Command};

fn helper(cache: &std::path::Path, command: &str) -> std::process::Output {
    Command::new(env!("CARGO_BIN_EXE_fillr-update"))
        .env("LOCALAPPDATA", cache)
        .env("XDG_CACHE_HOME", cache)
        .arg(command)
        .output()
        .unwrap()
}
#[test]
fn version_matches_packaged_version_without_creating_state() {
    let temp = tempfile::tempdir().unwrap();
    let result = helper(temp.path(), "--version");
    assert!(result.status.success());
    assert_eq!(
        String::from_utf8(result.stdout).unwrap().trim(),
        env!("CARGO_PKG_VERSION")
    );
    assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 0);
}
#[test]
fn unknown_command_does_not_create_state() {
    let temp = tempfile::tempdir().unwrap();
    assert!(!helper(temp.path(), "unknown-operation").status.success());
    assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 0);
}
#[cfg(target_os = "windows")]
#[test]
fn automatic_update_operations_are_unavailable_without_creating_state() {
    let temp = tempfile::tempdir().unwrap();
    for command in ["check", "check-auto", "download", "install-appimage"] {
        let result = helper(temp.path(), command);
        assert!(!result.status.success(), "{command} succeeded");
        assert!(
            String::from_utf8_lossy(&result.stderr).contains("Download the official ZIP"),
            "{command} did not direct users to the manual download"
        );
    }
    assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 0);
}
#[test]
fn relative_cache_is_rejected_by_real_helper() {
    let result = helper(std::path::Path::new("relative-cache"), "disable");
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("must be absolute"));
}
#[test]
fn concurrent_helper_operation_is_rejected_without_changing_state() {
    let temp = tempfile::tempdir().unwrap();
    let directory = temp.path().join("fillr/updates");
    fs::create_dir_all(&directory).unwrap();
    let lock = fs::File::create(directory.join("operation.lock")).unwrap();
    fs2::FileExt::lock_exclusive(&lock).unwrap();
    let result = helper(temp.path(), "disable");
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("Another update"));
    assert!(!directory.join("state.json").exists());
}
