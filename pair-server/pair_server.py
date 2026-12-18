#!/usr/bin/env python3
"""LegacyTune local pair-login server (Python standard library only).

Runs on your own machine/LAN for the duration of one login. It implements
the device-pair pattern on top of Spotify's official Authorization Code +
PKCE flow with *your own* Client ID:

  1. The app POSTs /pair/start and shows a short user_code.
  2. You open /pair/<user_code> in a browser on another device and follow
     the link to Spotify's authorize page.
  3. Spotify redirects to /callback on this server; the server exchanges
     the code for tokens using PKCE (no client secret anywhere).
  4. The app POSTs /pair/poll with its device_code and receives the
     tokens exactly once; the session is then deleted.

Tokens live in RAM only, sessions expire after a short TTL, and nothing
is written to disk. Stop the server after logging in. Maintainer:
Ben-bit-code208. Not affiliated with Spotify.
"""
import argparse
import base64
import hashlib
import html
import json
import os
import secrets
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DEFAULT_PORT = 8765
DEFAULT_TTL = 600          # seconds a pair session stays valid
POLL_INTERVAL = 3          # seconds the app should wait between polls
TOKEN_URL = "https://accounts.spotify.com/api/token"
AUTHORIZE_URL = "https://accounts.spotify.com/authorize"
DEFAULT_SCOPES = (
    "user-read-private playlist-read-private playlist-read-collaborative "
    "user-read-playback-state user-modify-playback-state "
    "user-read-currently-playing"
)
# Unambiguous alphabet for the human-typed code (no 0/O, 1/I/L).
USER_CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


def _b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def pkce_pair():
    """Return (verifier, S256 challenge) per RFC 7636."""
    verifier = _b64url(secrets.token_bytes(48))  # 64 chars
    challenge = _b64url(hashlib.sha256(verifier.encode("ascii")).digest())
    return verifier, challenge


def exchange_code_for_tokens(code, redirect_uri, client_id, verifier):
    """POST the authorization code to Spotify's token endpoint (PKCE).

    Returns the parsed JSON dict. Raises ValueError with Spotify's error
    message on failure. No client secret is used or needed.
    """
    body = urllib.parse.urlencode({
        "grant_type": "authorization_code",
        "code": code,
        "redirect_uri": redirect_uri,
        "client_id": client_id,
        "code_verifier": verifier,
    }).encode("ascii")
    req = urllib.request.Request(
        TOKEN_URL, data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        try:
            payload = json.loads(exc.read().decode("utf-8"))
        except Exception:
            payload = {}
        raise ValueError(payload.get("error_description")
                         or payload.get("error")
                         or "Spotify token exchange failed (HTTP %d)"
                         % exc.code)
    except urllib.error.URLError as exc:
        raise ValueError("Cannot reach Spotify: %s" % exc.reason)
    if not payload.get("access_token"):
        raise ValueError("Spotify returned no access token")
    return payload


class PairStore:
    """In-RAM pair sessions. `clock` and `exchanger` are injectable
    for tests; the exchanger defaults to the real Spotify token call."""

    def __init__(self, ttl=DEFAULT_TTL, clock=time.time, exchanger=None,
                 default_client_id=""):
        self.ttl = ttl
        self.clock = clock
        self.exchanger = exchanger or exchange_code_for_tokens
        self.default_client_id = default_client_id
        self._lock = threading.Lock()
        self._by_device = {}
        self._by_user = {}
        self._by_state = {}

    # -- internal -----------------------------------------------------
    def _prune_locked(self):
        now = self.clock()
        for device_code in [dc for dc, s in self._by_device.items()
                            if s["expires_at"] <= now]:
            self._drop_locked(self._by_device[device_code])

    def _drop_locked(self, session):
        self._by_device.pop(session["device_code"], None)
        self._by_user.pop(session["user_code"], None)
        self._by_state.pop(session["state"], None)

    # -- API ----------------------------------------------------------
    def start(self, client_id="", scope=""):
        client_id = (client_id or self.default_client_id or "").strip()
        if not client_id:
            raise ValueError("client_id missing (send it in the request "
                             "or start the server with --client-id)")
        scope = (scope or DEFAULT_SCOPES).strip()
        if len(scope) > 500 or any(c in scope for c in "<>\"'"):
            raise ValueError("invalid scope")
        verifier, challenge = pkce_pair()
        with self._lock:
            self._prune_locked()
            while True:
                user_code = "".join(secrets.choice(USER_CODE_ALPHABET)
                                    for _ in range(8))
                if user_code not in self._by_user:
                    break
            session = {
                "user_code": user_code,
                "device_code": secrets.token_urlsafe(32),
                "state": secrets.token_urlsafe(24),
                "client_id": client_id,
                "scope": scope,
                "verifier": verifier,
                "challenge": challenge,
                "redirect_uri": None,
                "tokens": None,
                "error": None,
                "expires_at": self.clock() + self.ttl,
            }
            self._by_device[session["device_code"]] = session
            self._by_user[user_code] = session
            self._by_state[session["state"]] = session
        return {
            "user_code": session["user_code"],
            "device_code": session["device_code"],
            "expires_in": self.ttl,
            "interval": POLL_INTERVAL,
        }

    def authorize_url(self, user_code, redirect_uri):
        """Spotify authorize URL for the browser page; records the
        redirect_uri so /callback can use the exact same value."""
        with self._lock:
            self._prune_locked()
            session = self._by_user.get((user_code or "").strip().upper())
            if session is None:
                return None
            session["redirect_uri"] = redirect_uri
            params = {
                "client_id": session["client_id"],
                "response_type": "code",
                "redirect_uri": redirect_uri,
                "scope": session["scope"],
                "state": session["state"],
                "code_challenge_method": "S256",
                "code_challenge": session["challenge"],
            }
        return AUTHORIZE_URL + "?" + urllib.parse.urlencode(params)

    def complete_callback(self, code, state):
        """Handle Spotify's redirect. Returns True on success."""
        with self._lock:
            self._prune_locked()
            session = self._by_state.get(state or "")
            if session is None:
                raise ValueError("unknown or expired state")
            if not code:
                raise ValueError("missing authorization code")
            redirect_uri = session["redirect_uri"]
            client_id = session["client_id"]
            verifier = session["verifier"]
        # Network call outside the lock; session may expire meanwhile,
        # which poll() will then report as expired.
        tokens = self.exchanger(code, redirect_uri, client_id, verifier)
        with self._lock:
            if session["device_code"] in self._by_device:
                session["tokens"] = {
                    "access_token": tokens["access_token"],
                    "refresh_token": tokens.get("refresh_token"),
                    "expires_in": tokens.get("expires_in"),
                    "token_type": tokens.get("token_type", "Bearer"),
                    "scope": tokens.get("scope"),
                }
        return True

    def poll(self, device_code):
        """pending -> ready (tokens, exactly once) / error / expired."""
        with self._lock:
            session = self._by_device.get(device_code or "")
            if session is None:
                return {"status": "error", "error": "unknown device_code"}
            if session["expires_at"] <= self.clock():
                self._drop_locked(session)
                return {"status": "expired"}
            if session["tokens"] is not None:
                tokens = session["tokens"]
                self._drop_locked(session)  # one-time delivery
                return {"status": "ready", "tokens": tokens}
            return {"status": "pending", "interval": POLL_INTERVAL}


def make_handler(store, redirect_uri_override=""):
    class Handler(BaseHTTPRequestHandler):
        server_version = "LegacyTunePair/1.0"

        def log_message(self, fmt, *args):
            # Never log query strings: /callback carries code+state.
            path = urllib.parse.urlsplit(self.path).path
            print("%s %s" % (self.command, path))

        # -- helpers --------------------------------------------------
        def _send(self, code, body, content_type="application/json"):
            if isinstance(body, (dict, list)):
                body = json.dumps(body)
            data = body.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", content_type + "; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def _json_body(self):
            try:
                length = int(self.headers.get("Content-Length") or 0)
            except ValueError:
                length = 0
            if length <= 0 or length > 65536:
                return {}
            try:
                parsed = json.loads(self.rfile.read(length).decode("utf-8"))
                return parsed if isinstance(parsed, dict) else {}
            except (ValueError, UnicodeDecodeError):
                return {}

        def _redirect_uri(self):
            if redirect_uri_override:
                return redirect_uri_override
            host = self.headers.get("Host") or ("127.0.0.1:%d" % DEFAULT_PORT)
            return "http://%s/callback" % host

        # -- routes ---------------------------------------------------
        def do_GET(self):
            parsed = urllib.parse.urlsplit(self.path)
            if parsed.path == "/":
                self._send(200, "<h1>LegacyTune pair server</h1>"
                                "<p>Open <b>/pair/&lt;CODE&gt;</b> with the "
                                "code shown in the app.</p>",
                           "text/html")
            elif parsed.path.startswith("/pair/"):
                user_code = urllib.parse.unquote(parsed.path[len("/pair/"):])
                url = store.authorize_url(user_code, self._redirect_uri())
                if url is None:
                    self._send(404, "<h1>Code unknown or expired</h1>"
                                    "<p>Start Pair Login in the app again.</p>",
                               "text/html")
                    return
                self._send(200,
                           "<h1>LegacyTune login</h1>"
                           "<p>Code <b>%s</b> &mdash; continue to Spotify "
                           "and approve access for your own app:</p>"
                           "<p><a href=\"%s\">Log in with Spotify</a></p>"
                           % (html.escape(user_code.strip().upper()),
                              html.escape(url, quote=True)),
                           "text/html")
            elif parsed.path == "/callback":
                params = urllib.parse.parse_qs(parsed.query)
                if params.get("error"):
                    self._send(400, "<h1>Login cancelled</h1><p>%s</p>"
                                    % html.escape(params["error"][0]),
                               "text/html")
                    return
                try:
                    store.complete_callback(
                        (params.get("code") or [""])[0],
                        (params.get("state") or [""])[0])
                except ValueError as exc:
                    self._send(400, "<h1>Login failed</h1><p>%s</p>"
                                    % html.escape(str(exc)), "text/html")
                    return
                self._send(200, "<h1>Done</h1><p>Return to LegacyTune; "
                                "it will pick up the login automatically. "
                                "You can stop the pair server now.</p>",
                           "text/html")
            else:
                self._send(404, {"status": "error", "error": "not found"})

        def do_POST(self):
            parsed = urllib.parse.urlsplit(self.path)
            if parsed.path == "/pair/start":
                body = self._json_body()
                try:
                    result = store.start(body.get("client_id", ""),
                                         body.get("scope", ""))
                except ValueError as exc:
                    self._send(400, {"status": "error", "error": str(exc)})
                    return
                result["pair_path"] = "/pair/" + result["user_code"]
                self._send(200, result)
            elif parsed.path == "/pair/poll":
                body = self._json_body()
                result = store.poll(body.get("device_code", ""))
                self._send(404 if result["status"] == "error" else 200,
                           result)
            else:
                self._send(404, {"status": "error", "error": "not found"})

    return Handler


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="LegacyTune local pair-login server (login only; "
                    "stop it afterwards).")
    parser.add_argument("--host", default="0.0.0.0",
                        help="bind address (default 0.0.0.0, LAN-visible)")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--client-id",
                        default=os.environ.get("SPOTIFY_CLIENT_ID", ""),
                        help="your Spotify Client ID (or send it from "
                             "the app); never a client secret")
    parser.add_argument("--redirect-uri", default="",
                        help="exact redirect URI registered in the "
                             "Spotify Dashboard, e.g. "
                             "http://127.0.0.1:8765/callback when the "
                             "browser runs on this machine. Default: "
                             "derived from the Host header of the "
                             "/pair/<code> page.")
    parser.add_argument("--ttl", type=int, default=DEFAULT_TTL,
                        help="pair session lifetime in seconds")
    args = parser.parse_args(argv)

    store = PairStore(ttl=args.ttl, default_client_id=args.client_id)
    server = ThreadingHTTPServer(
        (args.host, args.port), make_handler(store, args.redirect_uri))
    print("LegacyTune pair server on http://%s:%d" % (args.host, args.port))
    print("In the app, set Pair server to http://<this-machine-LAN-IP>:%d"
          % args.port)
    if args.redirect_uri:
        print("Redirect URI (must match Spotify Dashboard exactly): %s"
              % args.redirect_uri)
    else:
        print("Redirect URI will be http://<host-you-open>/callback and "
              "must match the Spotify Dashboard exactly.")
    print("Login only. Stop with Ctrl+C afterwards. LAN only - do not "
          "port-forward this server.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
