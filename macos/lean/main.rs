//! Local build adapter for RustyClipper's file-only command and PNG subprocesses.
#![allow(dead_code)]

#[path = "engine/cli.rs"]
mod cli;
#[path = "engine/engine.rs"]
mod engine;
#[path = "engine/handoff.rs"]
mod handoff;
#[path = "engine/job.rs"]
mod job;
#[path = "engine/policy.rs"]
mod policy;
#[path = "engine/settings.rs"]
mod settings;

// job.rs also references a GUI-only *in-memory* TIFF clipboard converter.
// File inputs are always Input::Drop, including TIFF files that MediaWorker
// handles. Do not link a second desktop runtime for an unreachable branch.
extern crate self as rune_transfer;
mod clipboard {
    pub enum NoClipboard {}
    impl NoClipboard {
        pub fn png(&self) -> &[u8] {
            match *self {}
        }
    }
    pub fn tiff_to_png(_: &[u8]) -> Option<NoClipboard> {
        None
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    match args.next().as_deref() {
        Some("compress") => std::process::exit(cli::main(&args.collect::<Vec<_>>())),
        Some(mode @ ("--png-worker" | "--queue-worker")) => {
            let quality = settings::Quality::parse(&args.next().unwrap_or_default());
            if let Err(error) = job::worker(mode == "--queue-worker", false, quality) {
                eprintln!("{error}");
                std::process::exit(2);
            }
        }
        _ => {
            eprintln!("Usage: rustyclipper compress --help");
            std::process::exit(2);
        }
    }
}
