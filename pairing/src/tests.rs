// SPDX-License-Identifier: GPL-2.0-or-later
//! A made-up iPhone pairs with the app. The iPhone plays the side that starts.

use super::*;
use base64::{Engine as _, engine::general_purpose::STANDARD as B64};
use chacha20poly1305::{ChaCha20Poly1305, KeyInit, aead::Aead};
use hkdf::Hkdf;
use idevice_srp::{client::SrpClient, groups::G_3072};
use serde_json::{Value, json};
use sha2::Sha512;
use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::{Arc, Mutex, mpsc};

struct App {
    pairing: Arc<Pairing>,
    codes: mpsc::Receiver<Option<String>>,
    result: std::thread::JoinHandle<Option<Paired>>,
    key: Mutex<Vec<u8>>, // the app's public key, as the iPhone got it
}

fn app() -> App {
    let mut pairing = Pairing::open("The Last of Us", "this phone").unwrap();
    pairing.greeting = Duration::from_secs(1);
    let pairing = Arc::new(pairing);
    let (send, codes) = mpsc::channel();
    let own = pairing.clone();
    let result = std::thread::spawn(move || {
        runtime().unwrap().block_on(own.wait(|code| send.send(code.map(str::to_owned)).unwrap())).unwrap()
    });
    App { pairing, codes, result, key: Mutex::default() }
}

/// One JSON message of the exchange: "RPPairing", its length, its text.
fn send(stream: &mut TcpStream, message: Value) {
    let text = json!({"message": {"plain": {"_0": message}}, "originatedBy": "host", "sequenceNumber": 0}).to_string();
    stream.write_all(&[b"RPPairing", &(text.len() as u16).to_be_bytes()[..], text.as_bytes()].concat()).unwrap();
}

fn receive(stream: &mut TcpStream) -> Result<Value, String> {
    let mut head = [0; 11];
    stream.read_exact(&mut head).map_err(|e| e.to_string())?;
    assert_eq!(&head[..9], b"RPPairing");
    let mut text = vec![0; u16::from_be_bytes([head[9], head[10]]) as usize];
    stream.read_exact(&mut text).map_err(|e| e.to_string())?;
    let mut message: Value = serde_json::from_slice(&text).unwrap();
    assert_eq!(message["originatedBy"], "device");
    Ok(message["message"]["plain"]["_0"].take())
}

const IDENTIFIER: u8 = 1;
const SALT: u8 = 2;
const PUBLIC_KEY: u8 = 3;
const PROOF: u8 = 4;
const ENCRYPTED: u8 = 5;
const STATE: u8 = 6;
const ERROR: u8 = 7;
const SIGNATURE: u8 = 10;
const INFO: u8 = 17;

fn tlv(entries: &[(u8, &[u8])]) -> Vec<u8> {
    let mut bytes = Vec::new();
    for (kind, data) in entries {
        for part in data.chunks(255) {
            bytes.extend([*kind, part.len() as u8]);
            bytes.extend(part);
        }
    }
    bytes
}

fn parts(mut bytes: &[u8]) -> HashMap<u8, Vec<u8>> {
    let mut parts: HashMap<u8, Vec<u8>> = HashMap::new();
    while let [kind, size, rest @ ..] = bytes {
        let (data, next) = rest.split_at(*size as usize);
        parts.entry(*kind).or_default().extend(data);
        bytes = next;
    }
    parts
}

fn exchange(stream: &mut TcpStream, data: &[u8]) -> Result<HashMap<u8, Vec<u8>>, String> {
    send(stream, json!({"event": {"_0": {"pairingData": {"_0": {
        "data": B64.encode(data), "kind": "setupManualPairing", "sendingHost": "iPhone", "startNewSession": false}}}}}));
    let answer = receive(stream)?;
    let data = answer["event"]["_0"]["pairingData"]["_0"]["data"].as_str().unwrap();
    Ok(parts(&B64.decode(data).unwrap()))
}

fn derive(key: &[u8], salt: &str, info: &str) -> [u8; 32] {
    let mut out = [0; 32];
    Hkdf::<Sha512>::new(Some(salt.as_bytes()), key).expand(info.as_bytes(), &mut out).unwrap();
    out
}

const IRK: [u8; 16] = [7; 16];

/// What the iPhone tells about itself, in Apple's OPACK form.
fn about_iphone() -> Vec<u8> {
    let text = |t: &str| [&[0x61, t.len() as u8], t.as_bytes()].concat();
    let mut dictionary = vec![0xE5];
    dictionary.extend([text("altIRK"), [&[0x70 + 16], &IRK[..]].concat()].concat());
    for (key, value) in [("accountID", "ACCOUNT"), ("model", "iPhone18,1"), ("name", "My iPhone"), ("remotepairing_udid", "00008150-000000000000001C")] {
        dictionary.extend([text(key), text(value)].concat());
    }
    dictionary
}

/// What the iPhone does after "Pair with The Last of Us": greeting, code, exchange of keys (M1 to M6).
/// Gives the app's identifier and public key, as the iPhone got them.
fn phone(port: u16, code: impl FnOnce() -> String) -> Result<(Vec<u8>, Vec<u8>), String> {
    let mut stream = TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
    stream.set_read_timeout(Some(Duration::from_secs(20))).unwrap();
    send(&mut stream, json!({"request": {"_0": {"handshake": {"_0": {
        "hostOptions": {"attemptPairVerify": false}, "wireProtocolVersion": 26}}}}}));
    let hello = receive(&mut stream)?;
    let hello = &hello["response"]["_1"]["handshake"]["_0"];
    assert_eq!(hello["peerDeviceInfo"]["name"], "The Last of Us");
    assert_eq!(hello["deviceOptions"]["allowsPairSetup"], true);

    let m2 = exchange(&mut stream, &tlv(&[(0, &[0]), (STATE, &[1])]))?;
    assert_eq!(m2[&STATE], [2]);
    let code = code();
    let srp = SrpClient::<Sha512>::new(&G_3072);
    let secret = [0x5A; 32];
    let proof = srp.process_reply(&secret, b"Pair-Setup", code.as_bytes(), &m2[&SALT], &m2[&PUBLIC_KEY], false).unwrap();

    let m4 = exchange(&mut stream, &tlv(&[(STATE, &[3]), (PUBLIC_KEY, &srp.compute_public_ephemeral(&secret)), (PROOF, proof.proof())]))?;
    assert_eq!(m4[&STATE], [4]);
    if m4.contains_key(&ERROR) {
        return Err("wrong code".into());
    }
    proof.verify_server(&m4[&PROOF]).unwrap(); // the app knew the code as well

    let cipher = ChaCha20Poly1305::new(&derive(proof.key(), "Pair-Setup-Encrypt-Salt", "Pair-Setup-Encrypt-Info").into());
    let own = tlv(&[(IDENTIFIER, b"ACCOUNT"), (PUBLIC_KEY, &[1; 32]), (SIGNATURE, &[2; 64]), (INFO, &about_iphone())]);
    let sealed = cipher.encrypt(b"\0\0\0\0PS-Msg05".into(), &own[..]).unwrap();
    let m6 = exchange(&mut stream, &tlv(&[(ENCRYPTED, &sealed), (STATE, &[5])]))?;
    assert_eq!(m6[&STATE], [6]);
    let theirs = parts(&cipher.decrypt(b"\0\0\0\0PS-Msg06".into(), &m6[&ENCRYPTED][..]).unwrap());
    assert_eq!(theirs[&PUBLIC_KEY].len(), 32);
    Ok((theirs[&IDENTIFIER].clone(), theirs[&PUBLIC_KEY].clone()))
}

fn iphone(app: &App, type_code: impl Fn(String) -> String) -> Result<(), String> {
    let code = || type_code(app.codes.recv_timeout(Duration::from_secs(5)).unwrap().unwrap());
    let (identifier, key) = phone(app.pairing.port, code)?;
    assert_eq!(identifier, app.pairing.new_file().identifier().as_bytes());
    *app.key.lock().unwrap() = key;
    Ok(())
}

/// The other half of testPairing in qa/FolderFlowTests.mm: pairs with the launcher in the simulator.
/// They meet in the folder PAIRING_DIR: "port" and "code" come from there, "key" goes there.
#[test]
#[ignore = "needs the launcher"]
fn pairs_with_the_launcher() {
    let folder = std::path::PathBuf::from(std::env::var("PAIRING_DIR").unwrap());
    let read = |name: &str| {
        for _ in 0..1200 {
            if let Ok(text) = std::fs::read_to_string(folder.join(name)) {
                return text;
            }
            std::thread::sleep(Duration::from_millis(100));
        }
        panic!("no {name}");
    };
    let port = read("port").parse().unwrap();
    assert!(phone(port, || wrong(read("code1"))).is_err());
    let (_, key) = phone(port, || read("code2")).unwrap();
    std::fs::write(folder.join("key"), key).unwrap();
}

fn wrong(code: String) -> String {
    format!("{:06}", (code.parse::<u32>().unwrap() + 1) % 1_000_000)
}

#[test]
fn pairs_with_the_code() {
    let app = app();
    iphone(&app, |code| {
        assert!(code.len() == 6 && code.bytes().all(|b| b.is_ascii_digit()));
        code
    })
    .unwrap();
    let paired = app.result.join().unwrap().unwrap();
    let file = RpPairingFile::from_bytes(&paired.file).unwrap();
    assert_eq!(file.identifier(), app.pairing.new_file().identifier());
    assert_eq!(file.alt_irk(), Some(&IRK[..])); // the iPhone's key, needed to recognise it
    assert_eq!(file.public_key_bytes(), *app.key.lock().unwrap());
    assert_eq!(paired.device, "My iPhone");
}

#[test]
fn a_wrong_code_can_be_tried_again() {
    let app = app();
    assert!(iphone(&app, wrong).is_err());
    assert_eq!(app.codes.recv_timeout(Duration::from_secs(5)).unwrap(), None);
    iphone(&app, |code| code).unwrap();
    assert!(app.result.join().unwrap().is_some());
}

#[test]
fn nonsense_and_closed_connections_do_not_end_it() {
    let app = app();
    drop(TcpStream::connect((Ipv4Addr::LOCALHOST, app.pairing.port)).unwrap());
    TcpStream::connect((Ipv4Addr::LOCALHOST, app.pairing.port)).unwrap().write_all(b"GET / HTTP/1.1\r\n\r\n").unwrap();
    iphone(&app, |code| code).unwrap();
    assert!(app.result.join().unwrap().is_some());
}

#[test]
fn a_silent_connection_gives_way() {
    let app = app();
    let _silent = TcpStream::connect((Ipv4Addr::LOCALHOST, app.pairing.port)).unwrap();
    iphone(&app, |code| code).unwrap(); // after the greeting time
    assert!(app.result.join().unwrap().is_some());
}

#[test]
fn stops_at_any_time() {
    let waiting = app();
    std::thread::sleep(Duration::from_millis(100));
    waiting.pairing.stop();
    assert!(waiting.result.join().unwrap().is_none());
    // Before it waits.
    let pairing = Pairing::open("x", "y").unwrap();
    pairing.stop();
    assert!(runtime().unwrap().block_on(pairing.wait(|_| ())).unwrap().is_none());
    // While the code is being typed.
    let typing = app();
    let pairing = typing.pairing.clone();
    assert!(iphone(&typing, |code| { pairing.stop(); std::thread::sleep(Duration::from_millis(200)); code }).is_err());
    assert!(typing.result.join().unwrap().is_none());
}

#[test]
fn announces_what_settings_looks_for() {
    let long = "é".repeat(200);
    let pairing = Pairing::open(&long, "this phone").unwrap();
    let record = pairing.txt();
    let mut entries = HashMap::new();
    let mut rest = &record[..];
    while let [size, tail @ ..] = rest {
        let (entry, next) = tail.split_at(*size as usize);
        let (key, value) = std::str::from_utf8(entry).unwrap().split_once('=').unwrap();
        entries.insert(key, value);
        rest = next;
    }
    assert!(long.starts_with(entries["name"]) && entries["name"].len() > 200);
    assert_eq!(entries["identifier"], pairing.new_file().identifier());
    assert_eq!((entries["model"], entries["flags"]), ("Mac17,7", "1"));
    assert!(entries.contains_key("authTag") && entries.contains_key("ver") && entries.contains_key("minVer"));
    // The same installation keeps its identifier, another one has its own.
    assert_eq!(pairing.new_file().identifier(), Pairing::open("x", "this phone").unwrap().new_file().identifier());
    assert_ne!(pairing.new_file().identifier(), Pairing::open("x", "another").unwrap().new_file().identifier());
}
