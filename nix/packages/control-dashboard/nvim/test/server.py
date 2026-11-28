# A stand-in for control-dashboard-server: serves DIR/system.json and DIR/topic.json,
# appends each POST to DIR/posts (refusing bodies that say "refuse"), and over a
# WebSocket sends DIR/push whenever it appears. Usage: server.py PORT DIR
import base64, hashlib, http.server, os, sys, time

port, root = int(sys.argv[1]), sys.argv[2]


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body, kind='text/plain'):
        data = body.encode()
        self.send_response(code)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.headers.get('Upgrade', '').lower() == 'websocket':
            return self.socket()
        name = {'/api/system': 'system.json', '/api/topic': 'topic.json'}.get(self.path.partition('?')[0])
        if not name:
            return self.reply(404, 'Not found.')
        self.reply(200, open(os.path.join(root, name)).read(), 'application/json')

    def do_POST(self):
        body = self.rfile.read(int(self.headers['Content-Length'])).decode()
        with open(os.path.join(root, 'posts'), 'a') as f:
            f.write(self.path + ' ' + body + '\n')
        if 'refuse' in body:
            return self.reply(400, "This trigger doesn't wait to be sent.")
        self.reply(200, 'Sent')

    def socket(self):
        key = self.headers['Sec-WebSocket-Key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
        self.send_response(101)
        self.send_header('Upgrade', 'websocket')
        self.send_header('Connection', 'Upgrade')
        self.send_header('Sec-WebSocket-Accept', base64.b64encode(hashlib.sha1(key.encode()).digest()).decode())
        self.end_headers()
        push = os.path.join(root, 'push')
        try:
            while True:
                if os.path.exists(push):
                    data = open(push, 'rb').read()
                    os.remove(push)
                    self.wfile.write(bytes([0x81, len(data)]) + data)
                    self.wfile.flush()
                time.sleep(0.05)
        except OSError:
            pass


http.server.ThreadingHTTPServer(('127.0.0.1', port), Handler).serve_forever()
