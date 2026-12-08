//! "Who is locking this file?" for the Flutter UI.

use tm_core::{FileLockError, FileUse};

/// How a process uses the file.
pub enum FileUseKind {
    Open,
    WorkingDirectory,
    Executable,
    Mapped,
}

/// A process that uses the file or folder asked about.
pub struct FileUserInfo {
    pub pid: u32,
    pub name: String,
    pub uses: Vec<FileUseKind>,
    /// The file it holds (one of them, for a folder).
    pub path: String,
    /// The program's name as Windows shows it, if different from `name`.
    pub description: Option<String>,
    /// The Windows service, if the process is one.
    pub service: Option<String>,
    /// Ending the process would stop the system (Windows).
    pub critical: bool,
}

pub struct FileLockResult {
    /// The path does not exist (any more).
    pub not_found: bool,
    /// The path is a folder.
    pub is_folder: bool,
    pub users: Vec<FileUserInfo>,
    /// Processes that could not be checked (other users' processes).
    pub unchecked_processes: u32,
    /// Whether that number is exact; Windows only reports that there were
    /// some.
    pub unchecked_count_known: bool,
    /// The folder has more files than are checked (`max_files`).
    pub truncated: bool,
    pub max_files: u32,
}

/// The processes using `path`, a file or a folder (with everything in it).
pub fn find_file_users(path: String) -> anyhow::Result<FileLockResult> {
    let path = std::path::Path::new(&path);
    let report = match tm_core::file_users(path) {
        Ok(report) => report,
        Err(FileLockError::NotFound(_)) => {
            return Ok(FileLockResult {
                not_found: true,
                is_folder: false,
                users: Vec::new(),
                unchecked_processes: 0,
                unchecked_count_known: true,
                truncated: false,
                max_files: tm_core::FILE_LOCK_MAX_FILES as u32,
            })
        }
        Err(e) => return Err(anyhow::anyhow!(e)),
    };
    Ok(FileLockResult {
        not_found: false,
        is_folder: path.is_dir(),
        users: report
            .users
            .into_iter()
            .map(|u| FileUserInfo {
                pid: u.pid,
                name: u.name,
                uses: u
                    .uses
                    .into_iter()
                    .map(|k| match k {
                        FileUse::Open => FileUseKind::Open,
                        FileUse::WorkingDirectory => FileUseKind::WorkingDirectory,
                        FileUse::Executable => FileUseKind::Executable,
                        FileUse::Mapped => FileUseKind::Mapped,
                    })
                    .collect(),
                path: u.path,
                description: u.description,
                service: u.service,
                critical: u.critical,
            })
            .collect(),
        unchecked_processes: report.unchecked_processes,
        unchecked_count_known: report.unchecked_count_known,
        truncated: report.truncated,
        max_files: tm_core::FILE_LOCK_MAX_FILES as u32,
    })
}
