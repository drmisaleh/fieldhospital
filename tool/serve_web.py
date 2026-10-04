"""Serve build/web to phones and tablets on the same network.

    python3 tool/serve_web.py [port] [bind address]

Like `python3 -m http.server`, except that a path with no file behind it gets
index.html. The app uses path URLs (/patients/...), so a device reloading a
chart would otherwise get a 404 from the server instead of the app.
"""
import http.server, sys
from functools import partial
from pathlib import Path

WEB = Path(__file__).resolve().parent.parent / 'build' / 'web'


class SpaHandler(http.server.SimpleHTTPRequestHandler):
    def send_head(self):
        path = Path(self.translate_path(self.path))
        if not path.exists():
            self.path = '/index.html'
        return super().send_head()


if __name__ == '__main__':
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
    bind = sys.argv[2] if len(sys.argv) > 2 else '0.0.0.0'
    handler = partial(SpaHandler, directory=str(WEB))
    http.server.ThreadingHTTPServer((bind, port), handler).serve_forever()
