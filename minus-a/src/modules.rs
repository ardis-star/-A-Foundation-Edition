//! Module loading and resolution.
//!
//! A module is a source file. `import utils.math` loads `utils/math.ma` relative
//! to the importing file and exposes its declarations under the `utils.math`
//! prefix. A file may declare its own module path explicitly with
//! `module utils.math`; otherwise the path is derived from the import that
//! reached it.
//!
//! Resolution rules, documented in `docs/MODULES.md`:
//!
//! * imports are resolved relative to the directory of the importing file;
//! * each module is loaded once, no matter how many files import it;
//! * import cycles are rejected with the cycle spelled out;
//! * only `pub` declarations of an imported module are visible;
//! * names are used qualified (`utils.math.area`), so imports can never clash.
//!
//! Foundation packages are ordinary modules that live in a library directory
//! instead of next to the importing file. `import make.graphics` looks for
//! `make/graphics.ma` relative to the importing file first (so a project can
//! shadow a package), then through the library search path:
//!
//! 1. `$A_LIB` — colon-separated directories;
//! 2. `lib/` in any ancestor directory of the importing file (the repository
//!    layout: `<repo>/lib/make/*.ma`);
//! 3. `share/-a/lib`, `lib` and `lib/-a` next to the `-a` executable (installed
//!    layout);
//! 4. `~/.local/share/-a/lib`.
//!
//! The same rules apply to imports written *inside* a library file, which is how
//! `make.graphics` imports `make.math`.

use crate::ast::Program;
use crate::diagnostics::{semantic_error, CompileResult, Span};
use crate::lexer::lex;
use crate::parser::parse;
use std::collections::HashSet;
use std::path::{Path, PathBuf};

/// A loaded module and where it came from.
#[derive(Debug, Clone)]
pub struct LoadedModule {
    pub path: PathBuf,
    pub program: Program,
}

/// Load a root file and everything it imports.
///
/// The returned vector starts with the root module and continues with its
/// dependencies in depth-first import order.
pub fn load(root: &Path) -> CompileResult<Vec<LoadedModule>> {
    let mut loader = Loader {
        modules: Vec::new(),
        seen: HashSet::new(),
        stack: Vec::new(),
    };
    loader.load_file(root, &[])?;
    Ok(loader.finish())
}

/// Load -A source text that is not backed by a file, for tests and for
/// `--source` style entry points.
pub fn load_source(source: &str) -> CompileResult<Vec<LoadedModule>> {
    let mut loader = Loader {
        modules: Vec::new(),
        seen: HashSet::new(),
        stack: Vec::new(),
    };
    loader.parse_program(source, Path::new("main.ma"), &[], true)?;
    Ok(loader.finish())
}

/// Loaded modules, with the root program first and its imports after it.
///
/// Imports are discovered depth first, so the root is recorded last; the
/// semantic analyser treats the first program as the entry point, so the order
/// is normalised here instead of leaking load order into the checker.
fn finish_modules(modules: &mut Vec<LoadedModule>) {
    if let Some(root) = modules.pop() {
        modules.insert(0, root);
    }
}

/// Directory candidates searched for Foundation packages, in order.
fn library_roots(base_dir: &Path) -> Vec<PathBuf> {
    let mut roots: Vec<PathBuf> = Vec::new();
    if let Ok(list) = std::env::var("A_LIB") {
        for entry in list.split(':') {
            if !entry.is_empty() {
                roots.push(PathBuf::from(entry));
            }
        }
    }
    // `<repo>/lib` for any ancestor of the importing file: this is what makes
    // `examples/foo.ma` find `lib/make/graphics.ma` in a checkout.
    let mut cursor = Some(base_dir);
    while let Some(dir) = cursor {
        roots.push(dir.join("lib"));
        cursor = dir.parent();
    }
    // Development builds know their own source tree.
    if let Some(root) = option_env!("CARGO_MANIFEST_DIR") {
        roots.push(Path::new(root).join("..").join("lib"));
    }
    // Installed layouts, relative to the compiler binary.
    if let Ok(exe) = std::env::current_exe() {
        let mut dir = exe.parent().map(|p| p.to_path_buf());
        // `target/release/minus-a` -> look a few levels up as well.
        for _ in 0..3 {
            if let Some(current) = dir.clone() {
                roots.push(current.join("share").join("-a").join("lib"));
                roots.push(current.join("lib"));
                roots.push(current.join("lib").join("-a"));
                dir = current.parent().map(|p| p.to_path_buf());
            }
        }
    }
    if let Ok(home) = std::env::var("HOME") {
        roots.push(
            PathBuf::from(home)
                .join(".local")
                .join("share")
                .join("-a")
                .join("lib"),
        );
    }
    roots
}

/// Resolve one import to a file, relative first, then through the library path.
fn resolve_import(base_dir: &Path, path: &[String]) -> Option<PathBuf> {
    let mut candidate = base_dir.to_path_buf();
    for segment in &path[..path.len() - 1] {
        candidate.push(segment);
    }
    candidate.push(format!("{}.ma", path.last()?));
    if candidate.is_file() {
        return Some(candidate);
    }
    if path.first().map(|s| s.as_str()) != Some("make") {
        return None;
    }
    for root in library_roots(base_dir) {
        let mut candidate = root.clone();
        for segment in path {
            candidate.push(segment);
        }
        candidate.set_extension("ma");
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    None
}

/// A short description of where a failing `make.*` import was looked for.
fn describe_search(base_dir: &Path, path: &[String]) -> String {
    if path.first().map(|s| s.as_str()) != Some("make") {
        return String::new();
    }
    let roots = library_roots(base_dir);
    let shown: Vec<String> = roots
        .iter()
        .take(4)
        .map(|r| r.display().to_string())
        .collect();
    format!(
        " (searched {} and {} more; set $A_LIB to point at a Foundation library directory)",
        shown.join(", "),
        roots.len().saturating_sub(shown.len())
    )
}

struct Loader {
    modules: Vec<LoadedModule>,
    /// Canonical module paths already loaded.
    seen: HashSet<String>,
    /// Import stack, for cycle reporting.
    stack: Vec<String>,
}

impl Loader {
    fn finish(&mut self) -> Vec<LoadedModule> {
        finish_modules(&mut self.modules);
        std::mem::take(&mut self.modules)
    }

    fn load_file(&mut self, path: &Path, module_path: &[String]) -> CompileResult<()> {
        let key = if module_path.is_empty() {
            path.to_string_lossy().to_string()
        } else {
            module_path.join(".")
        };
        if self.stack.contains(&key) {
            let mut cycle = self.stack.clone();
            cycle.push(key.clone());
            return Err(semantic_error(
                format!(
                    "cyclic import detected: {}. -A Core does not support import cycles",
                    cycle.join(" -> ")
                ),
                Span::dummy(),
            ));
        }
        if self.seen.contains(&key) {
            return Ok(());
        }
        self.seen.insert(key.clone());

        let source = std::fs::read_to_string(path).map_err(|e| {
            semantic_error(
                format!("cannot read module '{}': {}", path.display(), e),
                Span::dummy(),
            )
        })?;
        self.stack.push(key);
        self.parse_program(&source, path, module_path, false)?;
        self.stack.pop();
        Ok(())
    }

    fn parse_program(
        &mut self,
        source: &str,
        path: &Path,
        module_path: &[String],
        is_root: bool,
    ) -> CompileResult<()> {
        let tokens = lex(source)?;
        let mut program = parse(tokens)?;
        // An explicit `module` header must agree with the path it is imported
        // through, otherwise the two names would silently disagree.
        if program.module_path.is_empty() {
            program.module_path = module_path.to_vec();
        } else if !module_path.is_empty() && program.module_path != module_path {
            return Err(semantic_error(
                format!(
                    "module '{}' is imported as '{}'; a module header must match the import path",
                    program.module_path.join("."),
                    module_path.join(".")
                ),
                Span::dummy(),
            ));
        }
        let effective: Vec<String> = program.module_path.clone();
        let _ = is_root;

        // Load imports first (depth-first), then record this module.
        let base_dir = path
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .to_path_buf();
        let imports = program.imports.clone();
        for import in imports {
            let candidate = match resolve_import(&base_dir, &import.path) {
                Some(path) => path,
                None => {
                    return Err(semantic_error(
                        format!(
                            "cannot read module '{}': no such file{}",
                            import.path.join("."),
                            describe_search(&base_dir, &import.path)
                        ),
                        Span::dummy(),
                    )
                    .with_hint(
                        "modules resolve relative to the importing file; Foundation packages resolve through the library path (`$A_LIB`, `lib/` in a parent directory, or the installed share/-a/lib)",
                    ))
                }
            };
            // The module name of an imported file is the path written in the
            // import statement, resolved relative to this file's directory; it
            // is not nested under the importer's own name.
            let target_path = import.path.clone();
            let _ = &effective;
            self.load_file(&candidate, &target_path)?;
        }

        // The root program keeps its (possibly empty) path; imports carry the
        // prefix they were reached through.
        self.modules.push(LoadedModule {
            path: path.to_path_buf(),
            program,
        });
        Ok(())
    }
}
