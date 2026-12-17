"""A stand-in for the OpenAI and Anthropic APIs, so the image tests can drive Codex and
Claude Code through a real tool call without an account. The first request asks the
agent to run a command; once its output comes back, the reply ends the session. Every
command output is appended to the log file, where run.sh looks for it."""

import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT, LOG = int(sys.argv[1]), sys.argv[2]


def log(text):
    with open(LOG, "a") as f:
        f.write(text + "\n")


def sse(handler, events):
    handler.send_response(200)
    handler.send_header("content-type", "text/event-stream")
    handler.end_headers()
    for event in events:
        handler.wfile.write(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n".encode())


def codex(handler, body):
    """OpenAI Responses API, as Codex calls it in code mode."""
    outputs = [i for i in body.get("input", []) if i.get("type", "").endswith("_call_output")]
    for output in outputs:
        log(json.dumps(output.get("output")))
    if outputs:
        item = {"type": "message", "role": "assistant", "id": "m1",
                "content": [{"type": "output_text", "text": "done"}]}
    else:
        item = {"type": "custom_tool_call", "id": "c1", "call_id": "call1", "name": "exec",
                "input": 'const r = await tools.exec_command({cmd: "echo CODEX_$((40+2))"}); text(JSON.stringify(r));'}
    usage = {"input_tokens": 1, "input_tokens_details": None, "output_tokens": 1,
             "output_tokens_details": None, "total_tokens": 2}
    sse(handler, [{"type": "response.created", "response": {"id": "r1"}},
                  {"type": "response.output_item.done", "output_index": 0, "item": item},
                  {"type": "response.completed", "response": {"id": "r1", "usage": usage}}])


def claude(handler, body):
    """Anthropic Messages API. Requests without a Bash tool (titles, summaries) get plain text."""
    results = [block for message in body.get("messages", []) if isinstance(message.get("content"), list)
               for block in message["content"] if block.get("type") == "tool_result"]
    for result in results:
        log(json.dumps(result.get("content")))
    has_bash = any(tool.get("name") == "Bash" for tool in body.get("tools", []))
    if has_bash and not results:
        block = {"type": "tool_use", "id": "toolu_1", "name": "Bash", "input": {}}
        delta = {"type": "input_json_delta",
                 "partial_json": json.dumps({"command": "echo CLAUDE_$((40+2))", "description": "Print a test value"})}
        stop = "tool_use"
    else:
        block, delta, stop = {"type": "text", "text": ""}, {"type": "text_delta", "text": "done"}, "end_turn"
    usage = {"input_tokens": 1, "output_tokens": 1}
    message = {"id": "msg_1", "type": "message", "role": "assistant", "model": body.get("model", "test"),
               "content": [], "stop_reason": None, "stop_sequence": None, "usage": usage}
    if not body.get("stream"):
        final = dict(block)
        if block["type"] == "tool_use":
            final["input"] = json.loads(delta["partial_json"])
        else:
            final["text"] = delta["text"]
        data = json.dumps({**message, "content": [final], "stop_reason": stop}).encode()
        handler.send_response(200)
        handler.send_header("content-type", "application/json")
        handler.end_headers()
        handler.wfile.write(data)
        return
    sse(handler, [{"type": "message_start", "message": message},
                  {"type": "content_block_start", "index": 0, "content_block": block},
                  {"type": "content_block_delta", "index": 0, "delta": delta},
                  {"type": "content_block_stop", "index": 0},
                  {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None},
                   "usage": {"output_tokens": 1}},
                  {"type": "message_stop"}])


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.send_response(404)
        self.end_headers()

    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        path = self.path.split("?")[0]
        if path.endswith("/responses"):
            codex(self, body)
        elif path.endswith("/messages/count_tokens"):
            data = b'{"input_tokens": 1}'
            self.send_response(200)
            self.send_header("content-type", "application/json")
            self.end_headers()
            self.wfile.write(data)
        elif path.endswith("/messages"):
            claude(self, body)
        else:
            self.send_response(404)
            self.end_headers()


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
