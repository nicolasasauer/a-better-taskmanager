//! Minimal wrapper around Windows performance counters (PDH). Works without
//! administrator rights. Rate counters are computed by PDH between two
//! [`Query::collect`] calls.

use windows_sys::Win32::Foundation::ERROR_SUCCESS;
use windows_sys::Win32::System::Performance::{
    PdhAddEnglishCounterW, PdhCloseQuery, PdhCollectQueryData, PdhGetFormattedCounterArrayW,
    PdhGetFormattedCounterValue, PdhOpenQueryW, PDH_FMT_COUNTERVALUE, PDH_FMT_COUNTERVALUE_ITEM_W,
    PDH_FMT_DOUBLE, PDH_MORE_DATA,
};

/// A counter handle within a [`Query`].
#[derive(Clone, Copy)]
pub struct Counter(isize);

pub struct Query(isize);

impl Query {
    pub fn open() -> Option<Self> {
        let mut query = 0;
        // SAFETY: valid out pointer; a null data source means live data.
        (unsafe { PdhOpenQueryW(std::ptr::null(), 0, &mut query) } == ERROR_SUCCESS)
            .then_some(Self(query))
    }

    /// Adds a counter by its English path, e.g. `\Memory\Pages Input/sec`
    /// (works on any display language). Wildcard instances (`(*)`) are read
    /// with [`Query::array`].
    pub fn add(&self, path: &str) -> Option<Counter> {
        let wide: Vec<u16> = path.encode_utf16().chain(Some(0)).collect();
        let mut counter = 0;
        // SAFETY: `wide` is NUL-terminated and outlives the call.
        let status = unsafe { PdhAddEnglishCounterW(self.0, wide.as_ptr(), 0, &mut counter) };
        (status == ERROR_SUCCESS).then_some(Counter(counter))
    }

    pub fn collect(&self) -> bool {
        // SAFETY: valid query handle.
        unsafe { PdhCollectQueryData(self.0) == ERROR_SUCCESS }
    }

    /// Current value of a single-instance counter.
    pub fn value(&self, counter: Counter) -> Option<f64> {
        // SAFETY: zeroed is a valid bit pattern for this plain C struct.
        let mut value: PDH_FMT_COUNTERVALUE = unsafe { std::mem::zeroed() };
        // SAFETY: valid counter handle and out pointer.
        let status = unsafe {
            PdhGetFormattedCounterValue(counter.0, PDH_FMT_DOUBLE, std::ptr::null_mut(), &mut value)
        };
        valid(status, &value)
    }

    /// Current values of a wildcard counter, by instance name.
    pub fn array(&self, counter: Counter) -> Vec<(String, f64)> {
        let mut size = 0u32;
        let mut count = 0u32;
        // SAFETY: a null buffer with size 0 asks for the required size.
        let status = unsafe {
            PdhGetFormattedCounterArrayW(
                counter.0,
                PDH_FMT_DOUBLE,
                &mut size,
                &mut count,
                std::ptr::null_mut(),
            )
        };
        if status != PDH_MORE_DATA || size == 0 {
            return Vec::new();
        }
        // u64 elements keep the buffer aligned for the item structs.
        let mut buffer = vec![0u64; (size as usize).div_ceil(8)];
        let items = buffer.as_mut_ptr().cast::<PDH_FMT_COUNTERVALUE_ITEM_W>();
        // SAFETY: the buffer holds at least `size` bytes, as PDH asked for.
        let status = unsafe {
            PdhGetFormattedCounterArrayW(counter.0, PDH_FMT_DOUBLE, &mut size, &mut count, items)
        };
        if status != ERROR_SUCCESS {
            return Vec::new();
        }
        (0..count as usize)
            .filter_map(|i| {
                // SAFETY: PDH wrote `count` items; names point into the buffer.
                let item = unsafe { &*items.add(i) };
                let name = unsafe { wide_to_string(item.szName) };
                valid(ERROR_SUCCESS, &item.FmtValue).map(|v| (name, v))
            })
            .collect()
    }
}

impl Drop for Query {
    fn drop(&mut self) {
        // SAFETY: the handle came from PdhOpenQueryW and is closed once.
        unsafe { PdhCloseQuery(self.0) };
    }
}

fn valid(status: u32, value: &PDH_FMT_COUNTERVALUE) -> Option<f64> {
    // CStatus 0 = valid data, 1 = new data.
    if status != ERROR_SUCCESS || value.CStatus > 1 {
        return None;
    }
    // SAFETY: PDH_FMT_DOUBLE fills the double variant.
    Some(unsafe { value.Anonymous.doubleValue })
}

/// # Safety
/// `ptr` must be null or point to a NUL-terminated UTF-16 string.
unsafe fn wide_to_string(ptr: *const u16) -> String {
    if ptr.is_null() {
        return String::new();
    }
    let mut len = 0;
    // SAFETY: guaranteed NUL-terminated by the caller.
    while unsafe { *ptr.add(len) } != 0 {
        len += 1;
    }
    // SAFETY: `len` elements were just read.
    String::from_utf16_lossy(unsafe { std::slice::from_raw_parts(ptr, len) })
}
