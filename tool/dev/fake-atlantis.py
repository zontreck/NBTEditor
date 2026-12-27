#!/usr/bin/env python3
"""Stands in for the Atlantis server, to try the app without an account.

    tool/dev/fake-atlantis.py [port]
    flutter run --dart-define=ATLANTIS_SERVER=http://localhost:8089

Any name and password sign in, and the account has a license. The app shows
what is in build/notices.json as announcements, and that file is read each time:
add one with a higher id to try a notification. Phones in the Android emulator
also need `adb reverse tcp:8089 tcp:8089`.

On a Mac, use tool/dev/macos-test-copy.sh instead of `flutter run`, or your own
sign-in gets replaced by this server's.
"""
import json
import pathlib
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8089
NOTICES = pathlib.Path(__file__).resolve().parents[2] / 'build' / 'notices.json'
EXAMPLE = [{
    'id': 1,
    'product': None,  # everyone, or nbt-editor, or nbt-editor-mobile
    'kind': 'news',  # or update, or maintenance
    'title': 'Welcome to announcements',
    'body': 'The first ones are not notified of.',
    'link': 'https://example.com/more',
    'sent_at': '2026-12-27T10:00:00.000Z',
}]
ANSWERS = {
    '/auth/login': {'access_token': 'a', 'refresh_token': 'r',
                    'account': {'id': '1', 'username': 'tester'}},
    '/auth/logout': {},
    '/license/launch': {'allowed': True, 'ticket': 'x.y.z'},
    '/license/nearby-key': {'key': 'CQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQk='},
}
ANSWERS['/auth/refresh'] = ANSWERS['/auth/login']


class Handler(BaseHTTPRequestHandler):
    def answer(self, status, body):
        body = json.dumps(body).encode()
        self.send_response(status)
        self.send_header('content-type', 'application/json')
        self.send_header('content-length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def not_found(self):
        self.answer(404, {'error': {'code': 'not_found', 'message': 'Not here.'}})

    def do_GET(self):
        url = urlparse(self.path)
        if url.path != '/notices':
            return self.not_found()
        query = parse_qs(url.query)
        after = int(query.get('after', ['0'])[0])
        product = query.get('product', [None])[0]
        self.answer(200, {'notices': [
            notice for notice in json.loads(NOTICES.read_text())
            if notice['id'] > after and notice.get('product') in (None, product)
        ]})

    def do_POST(self):
        self.rfile.read(int(self.headers.get('content-length', 0)))
        path = urlparse(self.path).path
        if path in ANSWERS:
            self.answer(200, ANSWERS[path])
        else:
            self.not_found()


if __name__ == '__main__':
    if not NOTICES.exists():
        NOTICES.parent.mkdir(exist_ok=True)
        NOTICES.write_text(json.dumps(EXAMPLE, indent=2))
    print(f'http://localhost:{PORT}, with announcements from {NOTICES}', flush=True)
    try:
        ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
    except KeyboardInterrupt:
        pass
