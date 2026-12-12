use crate::package;
use crate::*;
use regex::Regex;
use serde_json::json;
use sha2::{Digest, Sha256};
use std::sync::atomic::{AtomicUsize, Ordering};
struct Temporary(PathBuf);
impl Temporary {
    fn new() -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let p = root().join(format!(
            ".cache/native consumer {} {}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        std::fs::create_dir_all(&p).unwrap();
        Self(p)
    }
}
impl Drop for Temporary {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}
#[test]
fn source_distribution_is_complete_and_compiles_in_isolation() {
    let tmp = Temporary::new();
    let package_root = tmp.0.join("installed sources");
    package::export(&root(), &package_root).unwrap();
    assert!(package::export(&root(), &package_root).is_err());
    let inventory: serde_json::Value =
        serde_json::from_slice(&std::fs::read(package_root.join("ink.json")).unwrap()).unwrap();
    let expected = package::files(&root()).unwrap();
    let files = inventory["sha256"].as_object().unwrap();
    assert_eq!(files.len(), expected.len());
    assert_eq!(
        files.keys().filter(|p| p.starts_with("shaders/")).count(),
        5
    );
    for relative in &expected {
        let path = relative.to_str().unwrap();
        assert!(
            !path.starts_with("tools/")
                && !path.starts_with("tests/")
                && !path.ends_with(".ts")
                && !path.ends_with(".js")
        );
        let original = std::fs::read(root().join(path)).unwrap();
        let copy = std::fs::read(package_root.join(path)).unwrap();
        assert_eq!(original, copy);
        assert_eq!(files[path], format!("{:x}", Sha256::digest(&copy)));
    }
    let settings = json!({
        "std": root().join("../squid-lang/std"),
        "runtimeIndexChecks": true,
        "imports": {"kit/": package_root.join("lib")}
    });
    let examples: Vec<_> = expected
        .iter()
        .filter(|relative| {
            relative.starts_with("examples") && relative.extension() == Some("sq".as_ref())
        })
        .map(|relative| {
            let path = package_root.join(relative);
            Overlay {
                contents: Some(
                    std::fs::read_to_string(&path)
                        .unwrap()
                        .replace("ink/", "kit/"),
                ),
                path: path.display().to_string(),
            }
        })
        .collect();
    for (file, entry, arg) in [
        ("orbit", "orbit", std::f64::consts::FRAC_PI_2),
        ("ground", "height", 0.),
        ("physics", "fall", 10.),
        ("steps", "advance", 0.05),
        ("game", "sample", 0.5),
        ("navigation", "route", 0.),
        ("joints", "pendulum", 16.),
        ("ecs", "move", 0.5),
        ("collections", "example", 0.),
        ("incremental_ecs", "example", 0.),
        ("rollback", "two_peers", 40.),
        ("showcase_editor", "edit_and_play", 0.5),
    ] {
        let path = package_root.join(format!("examples/{file}.sq"));
        let mut compiler = plugins()
            .compiler_with_settings(&path, Some(&settings))
            .unwrap();
        let bytes = match compiler.build(&examples).unwrap() {
            BuildResult::Built(bytes) => bytes,
            BuildResult::Rejected(errors) => panic!("{file}: {errors:?}"),
        };
        compiler.close().unwrap();
        let module = GuestModule::new(engine(), &bytes, None).unwrap();
        let mut f = Fixture::from_module(&module);
        if file == "incremental_ecs" {
            assert!(matches!(f.call(entry, ()).unwrap(), Value::ArrayU32(v) if v == [2, 2, 2, 1]));
            continue;
        }
        if file == "rollback" {
            let sum = |player: u32| (0..40 - 2).map(|i| (i * (player + 2)) % 5).sum::<u32>();
            let expected = [sum(0), sum(1), sum(0), sum(1), 1];
            assert!(matches!(f.call(entry, 40.).unwrap(), Value::ArrayU32(v) if v == expected));
            continue;
        }
        if file == "collections" {
            assert!(matches!(f.call(entry, ()).unwrap(), Value::ArrayU32(v) if v == [12, 15, 1]));
            continue;
        }
        if file == "ground" {
            assert_eq!(f.number(entry, arg), 1.5);
            continue;
        }
        let v = f.floats(entry, arg);
        match file {
            "orbit" => near_all(&v, &[-1., 0., 0.], 1e-6),
            "physics" => assert!(v[0] > 9.9 && v[0] < 10.),
            "steps" => {
                assert!(v[0] < 10. && v[1] >= v[0] && v[1] <= 10.);
                assert_eq!(v[4], 0.);
                assert_eq!(v[5], 3.);
                near(v[5] / 60. + v[3] + v[4], 0.05, 1e-6);
            }
            "game" => assert_eq!(v[1], 20.),
            "navigation" => assert_eq!(v[0], 7.),
            "joints" => near(v[2], 1., 0.002),
            "ecs" => near_all(&v, &[2., 4., 6.], 1e-6),
            "showcase_editor" => {
                assert_eq!(v[0], 2.);
                assert_eq!(v[1], 1.);
                assert!(v[2] > 2.0 && v[2] < 3.0, "{v:?}");
                near(v[3], 5., 1e-5);
                near(v[4], 1., 1e-5);
                assert!(v[5].is_finite(), "{v:?}");
            }
            _ => unreachable!(),
        }
    }
}
#[test]
fn documentation_and_workload_inventory_cover_the_source_library() {
    let files = package::files(&root()).unwrap();
    let modules: std::collections::BTreeSet<_> = files
        .iter()
        .filter_map(|p| {
            p.to_str()
                .unwrap()
                .strip_prefix("lib/")
                .map(|p| p.trim_end_matches(".sq").to_owned())
        })
        .collect();
    let measured: std::collections::BTreeSet<_> = crate::workloads::workloads()
        .into_iter()
        .flat_map(|w| w.modules)
        .collect();
    assert_eq!(modules, measured, "each module needs a benchmark workload");
    let library = root().join("lib").canonicalize().unwrap();
    let imports = Regex::new(r#"\b(?:from|import)\s*(?:\(\s*)?["']([^"']+)["']"#).unwrap();
    for module in &modules {
        let file = library.join(format!("{module}.sq"));
        let source = std::fs::read_to_string(&file).unwrap();
        let code: String = source
            .lines()
            .filter(|line| !line.trim_start().starts_with("//"))
            .collect::<Vec<_>>()
            .join("\n");
        for import in imports.captures_iter(&code) {
            let path = &import[1];
            if path.starts_with("std/") || module.starts_with("pen/") && path.starts_with("pen/") {
                continue;
            }
            assert!(
                path.starts_with("./") || path.starts_with("../"),
                "{module}: core import outside Ink/std: {path}"
            );
            let dependency = file
                .parent()
                .unwrap()
                .join(format!("{path}.sq"))
                .canonicalize()
                .unwrap();
            assert!(
                dependency.starts_with(&library) && dependency.is_file(),
                "{module}: escaped library boundary: {path}"
            );
        }
    }
    let readme = std::fs::read_to_string(root().join("README.md")).unwrap();
    for m in &modules {
        assert!(readme.contains(&format!("ink/{m}")), "undocumented {m}");
    }
    let links = Regex::new(r"\[[^\]]+\]\(([^)]+)\)").unwrap();
    let fences = Regex::new(r"(?m)^```squid\n([\s\S]*?)^```").unwrap();
    let names = Regex::new(r#"["'`]ink/([a-z0-9_/]+)"#).unwrap();
    let mut examples = 0;
    for doc in [
        "README.md",
        "docs/architecture.md",
        "docs/squid.md",
        "docs/shaders.md",
    ] {
        let path = root().join(doc);
        let source = std::fs::read_to_string(&path).unwrap();
        for link in links.captures_iter(&source) {
            let href = &link[1];
            if href.starts_with("http") || href.starts_with('#') {
                continue;
            }
            let file = href.split('#').next().unwrap();
            assert!(
                path.parent().unwrap().join(file).is_file(),
                "{doc}: missing {href}"
            );
        }
        for name in names.captures_iter(&source) {
            let name = &name[1];
            assert!(
                modules.contains(name)
                    || name.ends_with('/') && modules.iter().any(|s| s.starts_with(name)),
                "{doc}: unknown {name}"
            );
        }
        for fence in fences.captures_iter(&source) {
            examples += 1;
            let code = &fence[1];
            let path = root().join(format!("tests/documented_{examples}.sq"));
            let mut f = Fixture::from_module(&compiled(
                path.to_str().unwrap(),
                &[Overlay {
                    path: path.display().to_string(),
                    contents: Some(code.into()),
                }],
            ));
            if code.contains("io orbit") {
                near_all(
                    &f.floats("orbit", std::f64::consts::FRAC_PI_2),
                    &[-1., 0., 0.],
                    1e-6,
                );
            } else if code.contains("io doubled") {
                assert!(f.words("doubled", 0).is_empty());
                assert_eq!(f.words("doubled", 4), [0, 2, 4, 6]);
            } else if code.contains("io checkpoint") {
                assert_eq!(f.words("checkpoint", ()), [3, 5]);
            } else if code.contains("io scene_draws") {
                assert_eq!(f.words("scene_draws", ()), [2, 2, 0, 30]);
            } else if code.contains("io shared_skin") {
                assert_eq!(f.words("shared_skin", ()), [2, 1, 0, 0]);
            } else if code.contains("io mesh_frames") {
                near_all(&f.floats("mesh_frames", ()), &[2., 5., 5.], 0.);
            } else if code.contains("io tracked_draws") {
                assert_eq!(f.words("tracked_draws", ()), [1, 0, 1]);
            } else if code.contains("io item") {
                assert_eq!(f.number("item", ()), 42.0);
            } else if code.contains("io component") {
                assert_eq!(f.number("component", ()), 17.0);
            } else {
                panic!("add a witness for {doc}'s example");
            }
        }
    }
    assert_eq!(examples, 9);
}
