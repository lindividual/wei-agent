from http.server import BaseHTTPRequestHandler, HTTPServer
import json, os, time


def chunk(delta, finish=None, usage=False):
    obj = {
        "id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1,
        "model": "deepseek-v4-flash",
        "choices": ([] if usage else [{"index": 0, "delta": delta, "finish_reason": finish}]),
    }
    if usage:
        obj["usage"] = {"prompt_tokens": 100, "completion_tokens": 12, "total_tokens": 112,
                        "prompt_cache_hit_tokens": 0,
                        "completion_tokens_details": {"reasoning_tokens": 0}}
    return ("data: " + json.dumps(obj, ensure_ascii=False) + "\n\n").encode()


def usage_frames(frames):
    return frames + [chunk({}, usage=True), b"data: [DONE]\n\n"]


def text_frames(text):
    pieces = [text[i:i + 8] for i in range(0, len(text), 8)]
    return usage_frames([chunk({"content": p}) for p in pieces] + [chunk({}, "stop")])


def read_tool_frames():
    args = json.dumps({"path": "moon.mod", "limit": 20}, separators=(",", ":"))
    call = {"index": 0, "id": "call_read_moon", "type": "function",
            "function": {"name": "read", "arguments": args}}
    return usage_frames([
        chunk({"content": "先读项目配置。"}),
        chunk({"tool_calls": [call]}),
        chunk({}, "tool_calls"),
    ])


def read_body(handler):
    if handler.headers.get('transfer-encoding', '').lower() == 'chunked':
        body = b''
        while True:
            line = handler.rfile.readline().strip()
            size = int(line.split(b';')[0] or b'0', 16)
            if size == 0:
                while handler.rfile.readline() not in (b'\r\n', b'\n', b''):
                    pass
                return body
            body += handler.rfile.read(size)
            handler.rfile.read(2)
    n = int(handler.headers.get('content-length', '0'))
    return handler.rfile.read(n)


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def do_POST(self):
        request = json.loads(read_body(self) or b"{}")
        followup = any(m.get("role") == "tool" for m in request.get("messages", []))
        if followup:
            frames = text_frames("读完 moon.mod。BUI 原型已经能通过真实工具调用继续回答。")
        else:
            frames = read_tool_frames()
        total = sum(len(x) for x in frames)
        self.send_response(200)
        self.send_header('content-type', 'text/event-stream')
        self.send_header('cache-control', 'no-cache')
        self.send_header('content-length', str(total))
        self.end_headers()
        try:
            for frame in frames:
                self.wfile.write(frame)
                self.wfile.flush()
                time.sleep(float(os.environ.get("WEI_MOCK_DELAY", "0.03")))
        except BrokenPipeError:
            pass

    def log_message(self, *args):
        pass


HTTPServer(('127.0.0.1', 18181), Handler).serve_forever()
