// SPDX-License-Identifier: GPL-2.0-or-later
//! From iOS 27 on, an iPhone can pair with a computer that it finds on the local network
//! (Settings, Privacy & Security, Developer Mode). This library plays that computer, so an app can
//! pair with the iPhone it runs on. The exchange itself is idevice's `PairableHost`; here are the
//! port, the attempts and the C interface (pairing.h).

use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::net::{Ipv4Addr, TcpListener};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use idevice::remote_pairing::{PairableHost, PairableHostInfo, RpPairingFile, RpPairingSocket};
use tokio::net::TcpStream;
use tokio::sync::Notify;

/// A connection that does not get as far as the code within this time is dropped, so that it cannot
/// keep the iPhone's own attempt waiting.
const GREETING: Duration = Duration::from_secs(15);

pub struct Pairing {
    listener: TcpListener,
    port: u16,
    identity: String,
    info: PairableHostInfo,
    greeting: Duration,
    stopped: AtomicBool,
    stop: Notify,
}

struct Paired {
    file: Vec<u8>,
    device: String,
}

impl Pairing {
    fn open(name: &str, identity: &str) -> std::io::Result<Self> {
        let listener = TcpListener::bind((Ipv4Addr::UNSPECIFIED, 0))?;
        listener.set_nonblocking(true)?;
        Ok(Self {
            port: listener.local_addr()?.port(),
            listener,
            identity: identity.into(),
            info: PairableHostInfo::generate(name, "Mac17,7"), // Settings lists computers only
            greeting: GREETING,
            stopped: AtomicBool::new(false),
            stop: Notify::new(),
        })
    }

    /// New keys, under the identifier of this installation.
    fn new_file(&self) -> RpPairingFile {
        RpPairingFile::generate(&self.identity)
    }

    fn txt(&self) -> Vec<u8> {
        let mut record = Vec::new();
        for (key, value) in self.info.mdns_txt_records(self.new_file().identifier()) {
            let entry = format!("{key}={value}");
            // The name is the only entry of free length.
            let bytes = &entry.as_bytes()[..entry.floor_char_boundary(255)];
            record.push(bytes.len() as u8);
            record.extend_from_slice(bytes);
        }
        record
    }

    fn stop(&self) {
        self.stopped.store(true, Ordering::SeqCst);
        self.stop.notify_one();
    }

    /// None when stopped.
    async fn wait(&self, code: impl Fn(Option<&str>)) -> std::io::Result<Option<Paired>> {
        let listener = tokio::net::TcpListener::from_std(self.listener.try_clone()?)?;
        let attempts = async {
            loop {
                let (stream, _) = listener.accept().await?;
                let shown = AtomicBool::new(false);
                let attempt = self.attempt(stream, |text: &str| {
                    shown.store(true, Ordering::SeqCst);
                    code(Some(text));
                });
                tokio::pin!(attempt);
                let mut result = tokio::time::timeout(self.greeting, &mut attempt).await.ok();
                if result.is_none() && shown.load(Ordering::SeqCst) {
                    result = Some(attempt.await); // someone is typing the code
                }
                match result {
                    Some(Ok(paired)) => return Ok(paired),
                    // A wrong code, or a connection that was given up. The iPhone may try again.
                    _ if shown.load(Ordering::SeqCst) => code(None),
                    _ => {}
                }
            }
        };
        if self.stopped.load(Ordering::SeqCst) {
            return Ok(None);
        }
        tokio::select! {
            biased;
            _ = self.stop.notified() => Ok(None),
            result = attempts => result.map(Some),
        }
    }

    async fn attempt(&self, stream: TcpStream, code: impl Fn(&str)) -> Result<Paired, idevice::IdeviceError> {
        let mut file = self.new_file();
        let mut host = PairableHost::new(RpPairingSocket::new_device(stream), self.info.clone());
        let device = host.accept(&mut file, async |text: String| code(&text)).await?;
        Ok(Paired { file: file.to_bytes(), device: device.name })
    }
}

fn runtime() -> std::io::Result<tokio::runtime::Runtime> {
    tokio::runtime::Builder::new_current_thread().enable_all().build()
}

fn c_text(text: &str) -> CString {
    CString::new(text.replace('\0', "")).unwrap_or_default()
}

unsafe fn copy(from: &[u8], to: *mut u8, size: usize) -> usize {
    if to.is_null() || from.len() > size {
        return 0;
    }
    unsafe { std::ptr::copy_nonoverlapping(from.as_ptr(), to, from.len()) };
    from.len()
}

/// # Safety
/// Both arguments are C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_open(name: *const c_char, identity: *const c_char) -> *mut Pairing {
    let (name, identity) = unsafe { (CStr::from_ptr(name), CStr::from_ptr(identity)) };
    match Pairing::open(&name.to_string_lossy(), &identity.to_string_lossy()) {
        Ok(pairing) => Box::into_raw(Box::new(pairing)),
        Err(_) => std::ptr::null_mut(),
    }
}

/// # Safety
/// `pairing` came from `pairing_open`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_port(pairing: *const Pairing) -> u16 {
    unsafe { &*pairing }.port
}

/// # Safety
/// `pairing` came from `pairing_open`; `text` has room for `size` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_service_name(pairing: *const Pairing, text: *mut c_char, size: usize) -> usize {
    let file = unsafe { &*pairing }.new_file();
    let name = c_text(file.identifier());
    unsafe { copy(name.as_bytes_with_nul(), text.cast(), size) }.saturating_sub(1)
}

/// # Safety
/// `pairing` came from `pairing_open`; `record` has room for `size` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_txt(pairing: *const Pairing, record: *mut u8, size: usize) -> usize {
    unsafe { copy(&(*pairing).txt(), record, size) }
}

#[repr(C)]
pub struct PairingEvents {
    context: *mut c_void,
    code: extern "C" fn(*mut c_void, *const c_char),
    paired: extern "C" fn(*mut c_void, *const u8, usize, *const c_char),
}

/// # Safety
/// `pairing` came from `pairing_open` and stays open during the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_wait(pairing: *const Pairing, events: PairingEvents) -> c_int {
    let pairing = unsafe { &*pairing };
    let result = runtime().and_then(|runtime| {
        runtime.block_on(pairing.wait(|code| match code.map(c_text) {
            Some(text) => (events.code)(events.context, text.as_ptr()),
            None => (events.code)(events.context, std::ptr::null()),
        }))
    });
    match result {
        Ok(Some(done)) => {
            let device = c_text(&done.device);
            (events.paired)(events.context, done.file.as_ptr(), done.file.len(), device.as_ptr());
            0
        }
        Ok(None) => 1,
        Err(_) => 2,
    }
}

/// # Safety
/// `pairing` came from `pairing_open` and is still open.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_stop(pairing: *const Pairing) {
    unsafe { &*pairing }.stop();
}

/// # Safety
/// `pairing` came from `pairing_open`, and no other call uses it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pairing_close(pairing: *mut Pairing) {
    if !pairing.is_null() {
        drop(unsafe { Box::from_raw(pairing) });
    }
}

#[cfg(test)]
mod tests;
