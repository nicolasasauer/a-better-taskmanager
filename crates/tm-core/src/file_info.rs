//! Who made and who signed a program file (Windows). Linux executables carry
//! neither, so there everything is `None`.

use std::path::Path;

/// Whether a program file is signed, as Windows checks it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SignatureState {
    /// Signed, and the signature is valid (embedded or via a Windows catalog).
    Valid,
    /// No signature, neither embedded nor in a catalog.
    Unsigned,
    /// Signed, but the signature doesn't check out (changed file, revoked or
    /// untrusted certificate).
    Invalid,
    /// Not checked (not Windows, or the file couldn't be read).
    #[default]
    Unknown,
}

/// What the program file says about itself.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct FileInfo {
    pub company: Option<String>,
    pub description: Option<String>,
    pub version: Option<String>,
    pub signature: SignatureState,
    /// Name of the signer, for a valid signature.
    pub signer: Option<String>,
}

/// Reads the version resource and checks the signature of `path`. Checking
/// can take a moment (catalog lookup); no network access is made.
pub fn read(path: &Path) -> FileInfo {
    imp::read(path)
}

/// Only the company named in the version resource of `path` – quick, no
/// signature check. `None` outside Windows.
pub fn company(path: &Path) -> Option<String> {
    imp::company(path)
}

#[cfg(not(windows))]
mod imp {
    use super::FileInfo;
    use std::path::Path;

    pub fn read(_path: &Path) -> FileInfo {
        FileInfo::default()
    }

    pub fn company(_path: &Path) -> Option<String> {
        None
    }
}

#[cfg(windows)]
mod imp {
    use super::{FileInfo, SignatureState};
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;

    use windows_sys::Win32::Foundation::{CloseHandle, HANDLE, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::Foundation::{GENERIC_READ, TRUST_E_NOSIGNATURE};
    use windows_sys::Win32::Security::Cryptography::Catalog::{
        CryptCATAdminAcquireContext2, CryptCATAdminCalcHashFromFileHandle2,
        CryptCATAdminEnumCatalogFromHash, CryptCATAdminReleaseCatalogContext,
        CryptCATAdminReleaseContext, CryptCATCatalogInfoFromContext, CATALOG_INFO,
    };
    use windows_sys::Win32::Security::Cryptography::{
        CertGetNameStringW, CERT_NAME_SIMPLE_DISPLAY_TYPE,
    };
    use windows_sys::Win32::Security::WinTrust::{
        WTHelperGetProvSignerFromChain, WTHelperProvDataFromStateData, WinVerifyTrust,
        WINTRUST_ACTION_GENERIC_VERIFY_V2, WINTRUST_CATALOG_INFO, WINTRUST_DATA,
        WINTRUST_FILE_INFO, WTD_CACHE_ONLY_URL_RETRIEVAL, WTD_CHOICE_CATALOG, WTD_CHOICE_FILE,
        WTD_REVOKE_NONE, WTD_STATEACTION_CLOSE, WTD_STATEACTION_VERIFY, WTD_UI_NONE,
    };
    use windows_sys::Win32::Storage::FileSystem::{
        CreateFileW, GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW, FILE_SHARE_READ,
        OPEN_EXISTING,
    };

    fn wide(s: &std::ffi::OsStr) -> Vec<u16> {
        s.encode_wide().chain(Some(0)).collect()
    }

    fn from_wide(ptr: *const u16, max: usize) -> Option<String> {
        if ptr.is_null() {
            return None;
        }
        // SAFETY: the caller passes a valid buffer of at least `max` units.
        let slice = unsafe { std::slice::from_raw_parts(ptr, max) };
        let len = slice.iter().position(|&c| c == 0).unwrap_or(max);
        let s = String::from_utf16_lossy(&slice[..len]).trim().to_string();
        (!s.is_empty()).then_some(s)
    }

    pub fn read(path: &Path) -> FileInfo {
        let path_w = wide(path.as_os_str());
        let (company, description, version) = version_info(&path_w);
        let (signature, signer) = signature(&path_w);
        FileInfo {
            company,
            description,
            version,
            signature,
            signer,
        }
    }

    pub fn company(path: &Path) -> Option<String> {
        version_info(&wide(path.as_os_str())).0
    }

    type Strings = (Option<String>, Option<String>, Option<String>);

    fn version_info(path: &[u16]) -> Strings {
        // SAFETY: buffers are sized by the API before use; returned
        // pointers point into `data`, which outlives them.
        unsafe {
            let size = GetFileVersionInfoSizeW(path.as_ptr(), std::ptr::null_mut());
            if size == 0 {
                return (None, None, None);
            }
            let mut data = vec![0u8; size as usize];
            if GetFileVersionInfoW(path.as_ptr(), 0, size, data.as_mut_ptr().cast()) == 0 {
                return (None, None, None);
            }
            let query = |sub: &str| -> Option<(*mut u16, u32)> {
                let sub: Vec<u16> = sub.encode_utf16().chain(Some(0)).collect();
                let mut ptr = std::ptr::null_mut();
                let mut len = 0u32;
                (VerQueryValueW(data.as_ptr().cast(), sub.as_ptr(), &mut ptr, &mut len) != 0
                    && len > 0)
                    .then_some((ptr.cast::<u16>(), len))
            };
            // The first language/code page pair, else US English Unicode.
            let lang = query("\\VarFileInfo\\Translation")
                .map(|(ptr, _)| {
                    let pair = ptr.cast::<u16>();
                    format!("{:04x}{:04x}", *pair, *pair.add(1))
                })
                .unwrap_or_else(|| "040904b0".into());
            let string = |name: &str| {
                query(&format!("\\StringFileInfo\\{lang}\\{name}"))
                    .and_then(|(ptr, len)| from_wide(ptr, len as usize))
            };
            (
                string("CompanyName"),
                string("FileDescription"),
                string("FileVersion"),
            )
        }
    }

    /// Verifies `data` and returns the state and signer name, then closes
    /// the verification state.
    unsafe fn verify(data: &mut WINTRUST_DATA) -> (i32, Option<String>) {
        let mut action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
        let status = WinVerifyTrust(
            std::ptr::null_mut(),
            &mut action,
            (data as *mut WINTRUST_DATA).cast(),
        );
        let mut signer = None;
        if status == 0 {
            let provider = WTHelperProvDataFromStateData(data.hWVTStateData);
            if !provider.is_null() {
                let sgnr = WTHelperGetProvSignerFromChain(provider, 0, 0, 0);
                if !sgnr.is_null() && (*sgnr).csCertChain > 0 && !(*sgnr).pasCertChain.is_null() {
                    let cert = (*(*sgnr).pasCertChain).pCert;
                    let mut name = [0u16; 256];
                    let n = CertGetNameStringW(
                        cert,
                        CERT_NAME_SIMPLE_DISPLAY_TYPE,
                        0,
                        std::ptr::null(),
                        name.as_mut_ptr(),
                        name.len() as u32,
                    );
                    if n > 1 {
                        signer = from_wide(name.as_ptr(), n as usize);
                    }
                }
            }
        }
        data.dwStateAction = WTD_STATEACTION_CLOSE;
        WinVerifyTrust(
            std::ptr::null_mut(),
            &mut action,
            (data as *mut WINTRUST_DATA).cast(),
        );
        (status, signer)
    }

    fn base_data() -> WINTRUST_DATA {
        // SAFETY: an all-zero WINTRUST_DATA is valid; fields are set below.
        let mut data: WINTRUST_DATA = unsafe { std::mem::zeroed() };
        data.cbStruct = std::mem::size_of::<WINTRUST_DATA>() as u32;
        data.dwUIChoice = WTD_UI_NONE;
        data.fdwRevocationChecks = WTD_REVOKE_NONE;
        data.dwStateAction = WTD_STATEACTION_VERIFY;
        // Never go online to check certificates.
        data.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL;
        data
    }

    fn signature(path: &[u16]) -> (SignatureState, Option<String>) {
        // SAFETY: the structs point at locals that outlive the calls.
        unsafe {
            let mut file = WINTRUST_FILE_INFO {
                cbStruct: std::mem::size_of::<WINTRUST_FILE_INFO>() as u32,
                pcwszFilePath: path.as_ptr(),
                hFile: std::ptr::null_mut(),
                pgKnownSubject: std::ptr::null_mut(),
            };
            let mut data = base_data();
            data.dwUnionChoice = WTD_CHOICE_FILE;
            data.Anonymous.pFile = &mut file;
            let (status, signer) = verify(&mut data);
            if status == 0 {
                return (SignatureState::Valid, signer);
            }
            if status != TRUST_E_NOSIGNATURE {
                return (SignatureState::Invalid, None);
            }
            // Many Windows programs are signed through a catalog instead.
            match catalog_signature(path) {
                Some(result) => result,
                None => (SignatureState::Unsigned, None),
            }
        }
    }

    /// The signature from a Windows catalog that lists the file's hash.
    unsafe fn catalog_signature(path: &[u16]) -> Option<(SignatureState, Option<String>)> {
        let handle: HANDLE = CreateFileW(
            path.as_ptr(),
            GENERIC_READ,
            FILE_SHARE_READ,
            std::ptr::null(),
            OPEN_EXISTING,
            0,
            std::ptr::null_mut(),
        );
        if handle == INVALID_HANDLE_VALUE {
            return None;
        }
        let sha256: Vec<u16> = "SHA256".encode_utf16().chain(Some(0)).collect();
        let mut admin = 0isize;
        if CryptCATAdminAcquireContext2(
            &mut admin,
            std::ptr::null(),
            sha256.as_ptr(),
            std::ptr::null(),
            0,
        ) == 0
        {
            CloseHandle(handle);
            return None;
        }
        let mut hash = [0u8; 64];
        let mut hash_len = hash.len() as u32;
        let hashed = CryptCATAdminCalcHashFromFileHandle2(
            admin,
            handle,
            &mut hash_len,
            hash.as_mut_ptr(),
            0,
        ) != 0;
        CloseHandle(handle);
        let mut result = None;
        if hashed {
            let catalog = CryptCATAdminEnumCatalogFromHash(
                admin,
                hash.as_ptr(),
                hash_len,
                0,
                std::ptr::null_mut(),
            );
            if catalog != 0 {
                let mut info: CATALOG_INFO = std::mem::zeroed();
                info.cbStruct = std::mem::size_of::<CATALOG_INFO>() as u32;
                if CryptCATCatalogInfoFromContext(catalog, &mut info, 0) != 0 {
                    let tag: Vec<u16> = hash[..hash_len as usize]
                        .iter()
                        .map(|b| format!("{b:02X}"))
                        .collect::<String>()
                        .encode_utf16()
                        .chain(Some(0))
                        .collect();
                    let mut cat = WINTRUST_CATALOG_INFO {
                        cbStruct: std::mem::size_of::<WINTRUST_CATALOG_INFO>() as u32,
                        dwCatalogVersion: 0,
                        pcwszCatalogFilePath: info.wszCatalogFile.as_ptr(),
                        pcwszMemberTag: tag.as_ptr(),
                        pcwszMemberFilePath: path.as_ptr(),
                        hMemberFile: std::ptr::null_mut(),
                        pbCalculatedFileHash: hash.as_mut_ptr(),
                        cbCalculatedFileHash: hash_len,
                        pcCatalogContext: std::ptr::null_mut(),
                        hCatAdmin: admin,
                    };
                    let mut data = base_data();
                    data.dwUnionChoice = WTD_CHOICE_CATALOG;
                    data.Anonymous.pCatalog = &mut cat;
                    let (status, signer) = verify(&mut data);
                    result = Some(if status == 0 {
                        (SignatureState::Valid, signer)
                    } else {
                        (SignatureState::Invalid, None)
                    });
                }
                CryptCATAdminReleaseCatalogContext(admin, catalog, 0);
            }
        }
        CryptCATAdminReleaseContext(admin, 0);
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(windows)]
    #[test]
    fn windows_programs_are_signed_by_microsoft() {
        let windir = std::env::var("WINDIR").unwrap_or_else(|_| r"C:\Windows".into());
        // explorer.exe: catalog-signed on most versions; notepad likewise.
        for program in ["explorer.exe", r"System32\notepad.exe"] {
            let info = read(&Path::new(&windir).join(program));
            assert_eq!(info.signature, SignatureState::Valid, "{program}");
            assert!(info.signer.unwrap().contains("Microsoft"), "{program}");
            assert!(info.company.unwrap().contains("Microsoft"), "{program}");
            assert!(info.description.is_some(), "{program}");
        }
    }

    #[cfg(windows)]
    #[test]
    fn an_unsigned_file_says_so() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("plain.exe");
        std::fs::write(&path, b"MZ not really a program").unwrap();
        let info = read(&path);
        assert_ne!(info.signature, SignatureState::Valid);
        assert!(info.signer.is_none());
    }

    #[cfg(not(windows))]
    #[test]
    fn other_platforms_have_no_file_info() {
        assert_eq!(read(Path::new("/bin/sh")), FileInfo::default());
    }
}
