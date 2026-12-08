//! Program icons for the process list, as PNG.
//!
//! Windows: the icon inside the program file. Linux: the icon of the
//! application's `.desktop` entry, from the icon theme (PNG only).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// Edge length of the icons, in pixels; the app scales them down.
pub const ICON_SIZE: u32 = 32;

/// Icons already looked up, by program path (or name), including misses.
static CACHE: Mutex<Option<HashMap<String, Option<Vec<u8>>>>> = Mutex::new(None);

/// The icon of the process `name` running `exe`, as PNG bytes, or `None`
/// when there is none to show. Looked up once per program.
pub fn process_icon(name: &str, exe: Option<&Path>) -> Option<Vec<u8>> {
    let key = exe
        .map(|e| e.to_string_lossy().to_lowercase())
        .unwrap_or_else(|| name.to_lowercase());
    if let Some(hit) = CACHE
        .lock()
        .ok()?
        .get_or_insert_with(HashMap::new)
        .get(&key)
    {
        return hit.clone();
    }
    let icon = imp::icon(name, exe);
    if let Ok(mut cache) = CACHE.lock() {
        cache
            .get_or_insert_with(HashMap::new)
            .insert(key, icon.clone());
    }
    icon
}

/// Encodes `rgba` (`size` × `size`, 8 bits per channel) as PNG.
#[cfg_attr(not(windows), allow(dead_code))]
fn encode_png(rgba: &[u8], size: u32) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut out, size, size);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header().ok()?;
        writer.write_image_data(rgba).ok()?;
    }
    Some(out)
}

#[cfg(windows)]
mod imp {
    use std::path::Path;
    use windows_sys::Win32::Graphics::Gdi::{
        CreateCompatibleDC, DeleteDC, DeleteObject, GetDIBits, BITMAPINFO, BITMAPINFOHEADER,
        BI_RGB, DIB_RGB_COLORS,
    };
    use windows_sys::Win32::UI::Shell::ExtractIconExW;
    use windows_sys::Win32::UI::WindowsAndMessaging::{
        DestroyIcon, DrawIconEx, GetIconInfo, DI_NORMAL, HICON, ICONINFO,
    };

    pub fn icon(_name: &str, exe: Option<&Path>) -> Option<Vec<u8>> {
        let exe = exe?;
        let wide: Vec<u16> = exe
            .as_os_str()
            .to_string_lossy()
            .encode_utf16()
            .chain([0])
            .collect();
        let mut large: HICON = std::ptr::null_mut();
        // SAFETY: `wide` is NUL-terminated; we ask for one large icon.
        let count =
            unsafe { ExtractIconExW(wide.as_ptr(), 0, &mut large, std::ptr::null_mut(), 1) };
        if count == 0 || large.is_null() {
            return None;
        }
        let rgba = pixels(large);
        // SAFETY: `large` was returned by ExtractIconExW for us.
        unsafe { DestroyIcon(large) };
        super::encode_png(&rgba?, super::ICON_SIZE)
    }

    /// Draws `icon` into a 32-bit bitmap and reads it back as RGBA.
    fn pixels(icon: HICON) -> Option<Vec<u8>> {
        use windows_sys::Win32::Graphics::Gdi::{CreateDIBSection, SelectObject, HBITMAP};
        let size = super::ICON_SIZE as i32;
        // SAFETY: plain GDI calls on objects created and freed here.
        unsafe {
            let mut info: ICONINFO = std::mem::zeroed();
            if GetIconInfo(icon, &mut info) == 0 {
                return None;
            }
            // Only needed to learn whether the icon exists; we draw it below.
            if !info.hbmColor.is_null() {
                DeleteObject(info.hbmColor);
            }
            if !info.hbmMask.is_null() {
                DeleteObject(info.hbmMask);
            }

            let dc = CreateCompatibleDC(std::ptr::null_mut());
            if dc.is_null() {
                return None;
            }
            let mut bmi: BITMAPINFO = std::mem::zeroed();
            bmi.bmiHeader.biSize = std::mem::size_of::<BITMAPINFOHEADER>() as u32;
            bmi.bmiHeader.biWidth = size;
            bmi.bmiHeader.biHeight = -size; // top-down
            bmi.bmiHeader.biPlanes = 1;
            bmi.bmiHeader.biBitCount = 32;
            bmi.bmiHeader.biCompression = BI_RGB;
            let mut bits = std::ptr::null_mut();
            let bitmap: HBITMAP =
                CreateDIBSection(dc, &bmi, DIB_RGB_COLORS, &mut bits, std::ptr::null_mut(), 0);
            if bitmap.is_null() {
                DeleteDC(dc);
                return None;
            }
            let old = SelectObject(dc, bitmap);
            let drawn = DrawIconEx(
                dc,
                0,
                0,
                icon,
                size,
                size,
                0,
                std::ptr::null_mut(),
                DI_NORMAL,
            );
            let mut bgra = vec![0u8; (size * size * 4) as usize];
            let read = GetDIBits(
                dc,
                bitmap,
                0,
                size as u32,
                bgra.as_mut_ptr().cast(),
                &mut bmi,
                DIB_RGB_COLORS,
            );
            SelectObject(dc, old);
            DeleteObject(bitmap);
            DeleteDC(dc);
            if drawn == 0 || read == 0 {
                return None;
            }
            // Old icons without an alpha channel: whatever was drawn is
            // opaque.
            let (pixels, _) = bgra.as_chunks::<4>();
            let has_alpha = pixels.iter().any(|p| p[3] != 0);
            Some(
                pixels
                    .iter()
                    .flat_map(|p| {
                        let a = if has_alpha {
                            p[3]
                        } else if p[0] | p[1] | p[2] != 0 {
                            255
                        } else {
                            0
                        };
                        // DrawIconEx leaves premultiplied colours; undo it.
                        let un = |c: u8| {
                            if a == 0 || a == 255 {
                                c
                            } else {
                                ((c as u32 * 255 + a as u32 / 2) / a as u32).min(255) as u8
                            }
                        };
                        [un(p[2]), un(p[1]), un(p[0]), a]
                    })
                    .collect(),
            )
        }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::{find_icon, Roots};
    use std::path::Path;
    use std::sync::OnceLock;

    pub fn icon(name: &str, exe: Option<&Path>) -> Option<Vec<u8>> {
        static ROOTS: OnceLock<Roots> = OnceLock::new();
        let roots = ROOTS.get_or_init(Roots::from_env);
        let path = find_icon(roots, name, exe)?;
        std::fs::read(path).ok()
    }
}

/// Where Linux keeps `.desktop` entries and icons.
#[cfg_attr(windows, allow(dead_code))]
struct Roots {
    /// `share` directories, e.g. `/usr/share`, most specific first.
    data: Vec<PathBuf>,
}

#[cfg_attr(windows, allow(dead_code))]
impl Roots {
    fn from_env() -> Self {
        let mut data = Vec::new();
        let home = std::env::var_os("HOME").map(PathBuf::from);
        match std::env::var_os("XDG_DATA_HOME") {
            Some(d) => data.push(PathBuf::from(d)),
            None => data.extend(home.as_ref().map(|h| h.join(".local/share"))),
        }
        if let Some(h) = &home {
            data.push(h.join(".local/share/flatpak/exports/share"));
        }
        data.push(PathBuf::from("/var/lib/flatpak/exports/share"));
        let dirs = std::env::var("XDG_DATA_DIRS")
            .ok()
            .filter(|d| !d.is_empty())
            .unwrap_or_else(|| "/usr/local/share:/usr/share".into());
        data.extend(dirs.split(':').map(PathBuf::from));
        data.push(PathBuf::from("/var/lib/snapd/desktop"));
        Self { data }
    }
}

/// The icon file for the process `name` running `exe`: through the
/// `.desktop` entry whose command, window class or file name matches.
#[cfg_attr(windows, allow(dead_code))]
fn find_icon(roots: &Roots, name: &str, exe: Option<&Path>) -> Option<PathBuf> {
    let mut wanted: Vec<String> = Vec::new();
    if let Some(stem) = exe.and_then(|e| e.file_name()) {
        wanted.push(stem.to_string_lossy().to_lowercase());
    }
    wanted.push(name.to_lowercase());
    let icon = roots.data.iter().find_map(|share| {
        let dir = std::fs::read_dir(share.join("applications")).ok()?;
        dir.flatten().find_map(|entry| {
            let path = entry.path();
            if path.extension()? != "desktop" {
                return None;
            }
            let text = std::fs::read_to_string(&path).ok()?;
            let entry = DesktopEntry::parse(&text)?;
            let stem = path.file_stem()?.to_string_lossy().to_lowercase();
            let matches = wanted.iter().any(|w| {
                entry.exec.as_deref() == Some(w.as_str())
                    || entry.wm_class.as_deref() == Some(w.as_str())
                    || stem == *w
                    || stem.rsplit('.').next() == Some(w.as_str())
            });
            matches.then_some(entry.icon)
        })
    })?;
    resolve_icon(roots, &icon)
}

/// The PNG for an icon name from a `.desktop` entry.
#[cfg_attr(windows, allow(dead_code))]
fn resolve_icon(roots: &Roots, icon: &str) -> Option<PathBuf> {
    let direct = Path::new(icon);
    if direct.is_absolute() {
        return (direct.extension()? == "png" && direct.is_file()).then(|| direct.into());
    }
    const SIZES: [&str; 7] = [
        "48x48", "64x64", "32x32", "128x128", "256x256", "24x24", "512x512",
    ];
    for share in &roots.data {
        for theme in ["hicolor", "Adwaita", "breeze"] {
            for size in SIZES {
                let path = share
                    .join("icons")
                    .join(theme)
                    .join(size)
                    .join("apps")
                    .join(format!("{icon}.png"));
                if path.is_file() {
                    return Some(path);
                }
            }
        }
        let pixmap = share.join("pixmaps").join(format!("{icon}.png"));
        if pixmap.is_file() {
            return Some(pixmap);
        }
    }
    None
}

#[cfg_attr(windows, allow(dead_code))]
struct DesktopEntry {
    icon: String,
    /// File name of the program `Exec` starts, lower case.
    exec: Option<String>,
    wm_class: Option<String>,
}

#[cfg_attr(windows, allow(dead_code))]
impl DesktopEntry {
    fn parse(text: &str) -> Option<Self> {
        let mut in_entry = false;
        let (mut icon, mut exec, mut wm_class) = (None, None, None);
        for line in text.lines() {
            let line = line.trim();
            if line.starts_with('[') {
                in_entry = line == "[Desktop Entry]";
                continue;
            }
            if !in_entry {
                continue;
            }
            if let Some(v) = line.strip_prefix("Icon=") {
                icon = Some(v.trim().to_string());
            } else if let Some(v) = line.strip_prefix("Exec=") {
                exec = Self::program(v);
            } else if let Some(v) = line.strip_prefix("StartupWMClass=") {
                wm_class = Some(v.trim().to_lowercase());
            }
        }
        Some(Self {
            icon: icon.filter(|i| !i.is_empty())?,
            exec,
            wm_class,
        })
    }

    /// The program an `Exec=` line starts, skipping `env VAR=…` prefixes.
    fn program(exec: &str) -> Option<String> {
        let mut words = exec.split_whitespace().map(|w| w.trim_matches('"'));
        let mut first = words.next()?;
        if Path::new(first).file_name()?.to_str()? == "env" {
            first = words.find(|w| !w.contains('='))?;
        }
        Some(
            Path::new(first)
                .file_name()?
                .to_string_lossy()
                .to_lowercase(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_the_icon_through_the_desktop_entry() {
        let dir = tempfile::tempdir().unwrap();
        let share = dir.path().join("share");
        let apps = share.join("applications");
        let icons = share.join("icons/hicolor/48x48/apps");
        std::fs::create_dir_all(&apps).unwrap();
        std::fs::create_dir_all(&icons).unwrap();
        std::fs::create_dir_all(share.join("pixmaps")).unwrap();
        std::fs::write(
            apps.join("org.example.Editor.desktop"),
            "[Desktop Entry]\nName=Editor\nExec=env FOO=1 /opt/editor/bin/editor %F\n\
             Icon=org.example.Editor\n\n[Desktop Action new]\nIcon=other\n",
        )
        .unwrap();
        std::fs::write(
            apps.join("viewer.desktop"),
            "[Desktop Entry]\nExec=view-it\nStartupWMClass=Viewer\nIcon=viewer\n",
        )
        .unwrap();
        std::fs::write(icons.join("org.example.Editor.png"), b"png").unwrap();
        std::fs::write(share.join("pixmaps/viewer.png"), b"png").unwrap();
        let roots = Roots {
            data: vec![share.clone()],
        };

        assert_eq!(
            find_icon(&roots, "editor", Some(Path::new("/opt/editor/bin/editor"))),
            Some(icons.join("org.example.Editor.png"))
        );
        // By window class, case-insensitive.
        assert_eq!(
            find_icon(&roots, "Viewer", None),
            Some(share.join("pixmaps/viewer.png"))
        );
        assert_eq!(find_icon(&roots, "unknown", None), None);
    }

    #[test]
    fn encodes_png() {
        let png = encode_png(&[255u8; 4 * 4 * 4], 4).unwrap();
        assert_eq!(&png[1..4], b"PNG");
    }

    #[cfg(windows)]
    #[test]
    fn reads_the_icon_of_a_windows_program() {
        let windir = std::env::var_os("WINDIR").unwrap();
        let notepad = Path::new(&windir).join("System32").join("notepad.exe");
        let png = process_icon("notepad.exe", Some(&notepad)).expect("an icon");
        assert_eq!(&png[1..4], b"PNG");
        // Cached: the same bytes again.
        assert_eq!(process_icon("notepad.exe", Some(&notepad)), Some(png));
    }
}
