//! The MCP protocol: JSON-RPC 2.0 messages, one per line, over stdin and
//! stdout. Only what a tools-only server needs: `initialize`, `ping`,
//! `tools/list` and `tools/call`.

use std::path::PathBuf;

use serde_json::{json, Value};
use tm_core::mcp::{McpAccess, McpSettings};

use crate::tools::{self, Context};

/// Protocol versions this server speaks, newest first.
const PROTOCOL_VERSIONS: &[&str] = &["2025-06-18", "2025-03-26", "2024-11-05"];

const INSTRUCTIONS: &str = "Tools of GlassTask, a task manager on this computer. \
They read what the computer is doing now (CPU, memory, disks, network, GPU, processes) and \
what it was doing earlier (a local history with notable events), and change nothing. Start \
with system_overview; use history, events and processes_at for questions like 'why was my \
computer slow ten minutes ago?'. Times are UTC (ISO 8601) with seconds_ago for orientation. \
The user chooses in the app's settings which tools are available.";

/// Answers MCP requests.
pub struct Server {
    ctx: Context,
    settings: Box<dyn Fn() -> McpSettings>,
}

impl Server {
    /// A server that reads the settings the app saved, before every request.
    pub fn new() -> Self {
        Self::with(
            Box::new(tm_core::mcp::load),
            Some(tm_core::agent::history_dir(&tm_core::agent::data_dir())),
        )
    }

    /// A server with the given settings source and background-service
    /// history (for tests).
    pub fn with(settings: Box<dyn Fn() -> McpSettings>, agent_history: Option<PathBuf>) -> Self {
        Self {
            ctx: Context::new(agent_history),
            settings,
        }
    }

    /// Handles one line of input; returns the line to answer, if any
    /// (notifications get none).
    pub fn handle_line(&mut self, line: &str) -> Option<String> {
        let reply = match serde_json::from_str::<Value>(line) {
            Ok(Value::Array(batch)) if batch.is_empty() => {
                Some(error(Value::Null, -32600, "invalid request: empty batch"))
            }
            Ok(Value::Array(batch)) => {
                let replies: Vec<Value> = batch.iter().filter_map(|m| self.handle(m)).collect();
                (!replies.is_empty()).then_some(Value::Array(replies))
            }
            Ok(message) => self.handle(&message),
            Err(e) => Some(error(Value::Null, -32700, &format!("parse error: {e}"))),
        };
        reply.map(|r| r.to_string())
    }

    /// Handles one JSON-RPC message.
    pub fn handle(&mut self, message: &Value) -> Option<Value> {
        if !message.is_object() {
            return Some(error(Value::Null, -32600, "invalid request"));
        }
        let method = message.get("method").and_then(Value::as_str);
        let id = message.get("id").cloned();
        let Some(method) = method else {
            // A response to something we never ask, or garbage.
            return id.map(|id| error(id, -32600, "invalid request"));
        };
        // Notifications (no id) are never answered.
        let id = id?;
        let params = message.get("params").cloned().unwrap_or(Value::Null);
        let result = match method {
            "initialize" => Ok(initialize(&params)),
            "ping" => Ok(json!({})),
            "tools/list" => Ok(self.list_tools()),
            "tools/call" => self.call_tool(&params),
            _ => Err((-32601, format!("method not found: {method}"))),
        };
        Some(match result {
            Ok(result) => json!({"jsonrpc": "2.0", "id": id, "result": result}),
            Err((code, text)) => error(id, code, &text),
        })
    }

    fn list_tools(&self) -> Value {
        let settings = (self.settings)();
        let tools: Vec<Value> = tools::definitions()
            .into_iter()
            .filter(|t| settings.allows(t["name"].as_str().unwrap_or_default()))
            .collect();
        json!({ "tools": tools })
    }

    fn call_tool(&mut self, params: &Value) -> Result<Value, (i64, String)> {
        let name = params
            .get("name")
            .and_then(Value::as_str)
            .ok_or((-32602, "missing tool name".to_string()))?;
        if !tm_core::mcp::READ_TOOLS.contains(&name) {
            return Err((-32602, format!("unknown tool: {name}")));
        }
        let settings = (self.settings)();
        if settings.access == McpAccess::Off {
            return Ok(tool_error(
                "GlassTask doesn't allow AI assistants right now \
                 (Settings → AI assistants). Ask the user to allow reading there.",
            ));
        }
        if !settings.allows(name) {
            return Ok(tool_error(&format!(
                "The tool {name} is turned off in the settings of GlassTask \
                 (Settings → AI assistants). Ask the user to turn it on there."
            )));
        }
        let args = params.get("arguments").cloned().unwrap_or(json!({}));
        Ok(match tools::call(name, &args, &mut self.ctx, &settings) {
            Ok(value) => json!({
                "content": [{"type": "text", "text": value.to_string()}],
                "structuredContent": value,
                "isError": false,
            }),
            Err(text) => tool_error(&text),
        })
    }
}

impl Default for Server {
    fn default() -> Self {
        Self::new()
    }
}

fn initialize(params: &Value) -> Value {
    let asked = params.get("protocolVersion").and_then(Value::as_str);
    let version = asked
        .filter(|v| PROTOCOL_VERSIONS.contains(v))
        .unwrap_or(PROTOCOL_VERSIONS[0]);
    json!({
        "protocolVersion": version,
        "capabilities": { "tools": { "listChanged": false } },
        "serverInfo": {
            "name": "glasstask",
            "title": "GlassTask",
            "version": env!("CARGO_PKG_VERSION"),
        },
        "instructions": INSTRUCTIONS,
    })
}

fn tool_error(text: &str) -> Value {
    json!({"content": [{"type": "text", "text": text}], "isError": true})
}

fn error(id: Value, code: i64, message: &str) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}})
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Reading allowed, nothing turned off.
    fn reading() -> McpSettings {
        McpSettings {
            access: McpAccess::Read,
            ..Default::default()
        }
    }

    fn server(settings: McpSettings) -> Server {
        Server::with(Box::new(move || settings.clone()), None)
    }

    fn call(s: &mut Server, method: &str, params: Value) -> Value {
        s.handle(&json!({"jsonrpc": "2.0", "id": 7, "method": method, "params": params}))
            .unwrap()
    }

    #[test]
    fn initialises_with_a_version_both_sides_speak() {
        let mut s = server(McpSettings::default());
        let r = call(
            &mut s,
            "initialize",
            json!({"protocolVersion": "2025-03-26"}),
        );
        assert_eq!(r["id"], 7);
        assert_eq!(r["result"]["protocolVersion"], "2025-03-26");
        assert_eq!(r["result"]["serverInfo"]["name"], "glasstask");
        let r = call(
            &mut s,
            "initialize",
            json!({"protocolVersion": "1999-01-01"}),
        );
        assert_eq!(r["result"]["protocolVersion"], PROTOCOL_VERSIONS[0]);
    }

    #[test]
    fn notifications_get_no_answer_and_unknown_methods_an_error() {
        let mut s = server(McpSettings::default());
        assert_eq!(
            s.handle_line(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#),
            None
        );
        let r = call(&mut s, "resources/list", json!({}));
        assert_eq!(r["error"]["code"], -32601);
        let r: Value = serde_json::from_str(&s.handle_line("{not json").unwrap()).unwrap();
        assert_eq!(r["error"]["code"], -32700);
        assert_eq!(r["id"], Value::Null);
    }

    /// JSON-RPC 2.0: an empty batch and a message that isn't an object are
    /// invalid requests and are answered as such (not left unanswered).
    #[test]
    fn answers_invalid_requests() {
        let mut s = server(McpSettings::default());
        for line in ["[]", "5", r#""text""#, "[1]"] {
            let r: Value = serde_json::from_str(
                &s.handle_line(line)
                    .unwrap_or_else(|| panic!("no answer to {line}")),
            )
            .unwrap();
            let r = if r.is_array() { r[0].clone() } else { r };
            assert_eq!(r["error"]["code"], -32600, "{line}");
            assert_eq!(r["id"], Value::Null, "{line}");
        }
    }

    #[test]
    fn lists_only_the_tools_the_user_allowed() {
        let all = call(&mut server(reading()), "tools/list", json!({}));
        let names: Vec<&str> = all["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["name"].as_str().unwrap())
            .collect();
        assert_eq!(names, tm_core::mcp::READ_TOOLS);
        for t in all["result"]["tools"].as_array().unwrap() {
            assert_eq!(t["annotations"]["readOnlyHint"], true, "{}", t["name"]);
            assert_eq!(t["inputSchema"]["type"], "object", "{}", t["name"]);
        }

        let some = McpSettings {
            disabled: vec!["process_details".into()],
            ..reading()
        };
        let r = call(&mut server(some), "tools/list", json!({}));
        assert_eq!(
            r["result"]["tools"].as_array().unwrap().len(),
            names.len() - 1
        );

        let r = call(&mut server(McpSettings::default()), "tools/list", json!({}));
        assert_eq!(r["result"]["tools"], json!([]));
    }

    #[test]
    fn a_disabled_tool_explains_where_to_turn_it_on() {
        let settings = McpSettings {
            disabled: vec!["services".into()],
            ..reading()
        };
        let mut s = server(settings);
        let r = call(&mut s, "tools/call", json!({"name": "services"}));
        assert_eq!(r["result"]["isError"], true);
        let text = r["result"]["content"][0]["text"].as_str().unwrap();
        assert!(text.contains("turned off"), "{text}");

        let r = call(&mut s, "tools/call", json!({"name": "end_process"}));
        assert_eq!(r["error"]["code"], -32602);
    }

    #[test]
    fn says_when_assistants_are_not_allowed_at_all() {
        let mut s = server(McpSettings::default());
        let r = call(&mut s, "tools/call", json!({"name": "services"}));
        assert_eq!(r["result"]["isError"], true);
        let text = r["result"]["content"][0]["text"].as_str().unwrap();
        assert!(text.contains("allow reading"), "{text}");
    }

    #[test]
    fn a_call_answers_with_text_and_structured_content() {
        let mut s = server(reading());
        let r = call(&mut s, "tools/call", json!({"name": "system_overview"}));
        let result = &r["result"];
        assert_eq!(result["isError"], false, "{result}");
        let text: Value =
            serde_json::from_str(result["content"][0]["text"].as_str().unwrap()).unwrap();
        assert_eq!(text, result["structuredContent"]);
        assert!(
            result["structuredContent"]["memory"]["total_mib"]
                .as_f64()
                .unwrap()
                > 0.0
        );
    }
}
