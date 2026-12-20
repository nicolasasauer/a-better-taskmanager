//! `tm-mcp` – the optional MCP server of GlassTask.
//!
//! An AI assistant (Claude Desktop, Claude Code and other MCP clients) starts
//! it and talks to it over stdin/stdout. It reads what the computer is doing
//! – live through `tm-core`, earlier from the local history – and changes
//! nothing. Which tools it offers is chosen in the app's settings.

mod events;
mod server;
mod storage;
mod tools;

use std::io::{BufRead, Write};

const HELP: &str = "\
tm-mcp – MCP server of GlassTask (read-only)

Started by an AI assistant, not by hand. Add it to the assistant's MCP
configuration, for example for Claude Desktop:

  \"mcpServers\": { \"glasstask\": { \"command\": \"<path to tm-mcp>\" } }

or for Claude Code:  claude mcp add glasstask -- <path to tm-mcp>

Which tools it offers is chosen in the app: Settings → AI assistants.

Options:
  --help       this text
  --version    the version
";

fn main() {
    match std::env::args().nth(1).as_deref() {
        Some("--version" | "-V") => {
            println!("tm-mcp {}", env!("CARGO_PKG_VERSION"));
            return;
        }
        Some("--help" | "-h") => {
            print!("{HELP}");
            return;
        }
        Some(other) => {
            eprintln!("unknown option: {other}\n\n{HELP}");
            std::process::exit(2);
        }
        None => {}
    }
    let mut server = server::Server::new();
    let stdin = std::io::stdin().lock();
    let mut stdout = std::io::stdout().lock();
    for line in stdin.split(b'\n') {
        // Only a read error ends the server; a line that isn't UTF-8 is
        // answered with a parse error like any other bad line.
        let Ok(line) = line else { break };
        let line = String::from_utf8_lossy(&line);
        if line.trim().is_empty() {
            continue;
        }
        if let Some(reply) = server.handle_line(&line) {
            // The client went away: nothing left to do.
            if writeln!(stdout, "{reply}")
                .and_then(|()| stdout.flush())
                .is_err()
            {
                break;
            }
        }
    }
}
