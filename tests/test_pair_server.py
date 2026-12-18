"""Pair-server logic tests: codes, TTL, one-time tokens, wrong codes.

The Spotify token exchange is mocked; no network, no real credentials.
"""
import importlib.util
import json
import pathlib
import threading
import unittest
import urllib.parse
import urllib.request
from http.server import ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location(
    "pair_server", ROOT / "pair-server" / "pair_server.py")
pair_server = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pair_server)


class FakeClock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


def mock_exchanger(calls):
    def exchange(code, redirect_uri, client_id, verifier):
        calls.append((code, redirect_uri, client_id, verifier))
        return {"access_token": "AT-TEST", "refresh_token": "RT-TEST",
                "expires_in": 3600, "token_type": "Bearer"}
    return exchange


class TestPairStore(unittest.TestCase):
    def setUp(self):
        self.clock = FakeClock()
        self.calls = []
        self.store = pair_server.PairStore(
            ttl=600, clock=self.clock,
            exchanger=mock_exchanger(self.calls))

    def test_start_codes_and_authorize_url(self):
        result = self.store.start(client_id="my-client-id")
        self.assertEqual(len(result["user_code"]), 8)
        self.assertTrue(all(c in pair_server.USER_CODE_ALPHABET
                            for c in result["user_code"]))
        self.assertGreaterEqual(len(result["device_code"]), 32)
        self.assertEqual(result["expires_in"], 600)
        url = self.store.authorize_url(
            result["user_code"], "http://127.0.0.1:8765/callback")
        params = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
        self.assertEqual(params["client_id"], ["my-client-id"])
        self.assertEqual(params["redirect_uri"],
                         ["http://127.0.0.1:8765/callback"])
        self.assertEqual(params["code_challenge_method"], ["S256"])
        self.assertNotIn("client_secret", params)
        # Verifier must never leak into the browser URL.
        session = self.store._by_user[result["user_code"]]
        self.assertNotIn(session["verifier"], url)
        self.assertEqual(
            pair_server._b64url(__import__("hashlib").sha256(
                session["verifier"].encode()).digest()),
            params["code_challenge"][0])

    def test_start_requires_client_id(self):
        with self.assertRaises(ValueError):
            self.store.start()
        store = pair_server.PairStore(default_client_id="cfg-id")
        self.assertIn("user_code", store.start())

    def test_poll_pending_ready_exactly_once(self):
        result = self.store.start(client_id="cid")
        self.assertEqual(self.store.poll(result["device_code"])["status"],
                         "pending")
        url = self.store.authorize_url(
            result["user_code"], "http://127.0.0.1:8765/callback")
        state = urllib.parse.parse_qs(
            urllib.parse.urlsplit(url).query)["state"][0]
        self.assertTrue(self.store.complete_callback("CODE123", state))
        # Exchanger got code + exact redirect + client + verifier.
        self.assertEqual(self.calls[0][0], "CODE123")
        self.assertEqual(self.calls[0][1], "http://127.0.0.1:8765/callback")
        self.assertEqual(self.calls[0][2], "cid")
        ready = self.store.poll(result["device_code"])
        self.assertEqual(ready["status"], "ready")
        self.assertEqual(ready["tokens"]["access_token"], "AT-TEST")
        self.assertEqual(ready["tokens"]["refresh_token"], "RT-TEST")
        # One-time: second poll must not hand out tokens again.
        again = self.store.poll(result["device_code"])
        self.assertEqual(again["status"], "error")
        self.assertNotIn("tokens", again)

    def test_wrong_device_code_and_state(self):
        self.store.start(client_id="cid")
        self.assertEqual(self.store.poll("nope")["status"], "error")
        self.assertEqual(self.store.poll("")["status"], "error")
        with self.assertRaises(ValueError):
            self.store.complete_callback("CODE", "wrong-state")
        self.assertIsNone(self.store.authorize_url(
            "ZZZZZZZZ", "http://127.0.0.1:8765/callback"))

    def test_ttl_expiry(self):
        result = self.store.start(client_id="cid")
        self.clock.now += 601
        self.assertEqual(self.store.poll(result["device_code"])["status"],
                         "expired")
        self.assertIsNone(self.store.authorize_url(
            result["user_code"], "http://127.0.0.1:8765/callback"))


class TestPairHTTP(unittest.TestCase):
    def test_http_roundtrip_with_mock(self):
        calls = []
        store = pair_server.PairStore(exchanger=mock_exchanger(calls))
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0), pair_server.make_handler(store))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = "http://127.0.0.1:%d" % server.server_address[1]
        try:
            def post(path, payload):
                req = urllib.request.Request(
                    base + path, data=json.dumps(payload).encode(),
                    headers={"Content-Type": "application/json"})
                try:
                    with urllib.request.urlopen(req, timeout=5) as resp:
                        return resp.status, json.loads(resp.read())
                except urllib.error.HTTPError as exc:
                    return exc.code, json.loads(exc.read())

            status, started = post("/pair/start", {"client_id": "cid"})
            self.assertEqual(status, 200)
            status, polled = post("/pair/poll",
                                  {"device_code": started["device_code"]})
            self.assertEqual(polled["status"], "pending")
            status, wrong = post("/pair/poll", {"device_code": "wrong"})
            self.assertEqual(status, 404)
            self.assertEqual(wrong["status"], "error")
            with urllib.request.urlopen(
                    base + "/pair/" + started["user_code"], timeout=5) as resp:
                page = resp.read().decode()
            self.assertIn("accounts.spotify.com/authorize", page)
            self.assertIn(started["user_code"], page)
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
