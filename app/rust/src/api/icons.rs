//! Program icons for the process list.

use std::path::Path;

/// The icon of the process `name` running `exe_path`, as PNG, or `None`
/// when there is none. Cached per program, so asking again is cheap.
pub fn process_icon(name: String, exe_path: Option<String>) -> Option<Vec<u8>> {
    tm_core::icons::process_icon(&name, exe_path.as_deref().map(Path::new))
}
