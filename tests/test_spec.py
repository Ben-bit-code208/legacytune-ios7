"""Spec tests mirroring the ObjC PKCE / URL-building logic.

These verify the algorithms and URL shapes the app implements
(RFC 7636 PKCE, Spotify authorize URL, DoH JSON query URL) without
needing an iOS toolchain.
"""
import base64
import hashlib
import unittest
import urllib.parse


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def pkce_challenge(verifier: str) -> str:
    return b64url(hashlib.sha256(verifier.encode()).digest())


def authorization_url(client_id, redirect, scopes, state, challenge):
    q = urllib.parse.urlencode({
        "client_id": client_id,
        "response_type": "code",
        "redirect_uri": redirect,
        "scope": scopes,
        "state": state,
        "code_challenge_method": "S256",
        "code_challenge": challenge,
    })
    return "https://accounts.spotify.com/authorize?" + q


def doh_url(mode, host, custom=""):
    base = {
        "cloudflare": "https://cloudflare-dns.com/dns-query",
        "google": "https://dns.google/resolve",
        "custom": custom,
    }.get(mode)
    if not base or not base.startswith("https://"):
        return None
    sep = "&" if "?" in base else "?"
    return f"{base}{sep}name={urllib.parse.quote(host)}&type=A"


class TestPKCE(unittest.TestCase):
    def test_rfc7636_vector(self):
        # RFC 7636 Appendix B test vector.
        verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        self.assertEqual(
            pkce_challenge(verifier),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
        )

    def test_challenge_is_urlsafe_unpadded(self):
        c = pkce_challenge("x" * 64)
        self.assertNotIn("=", c)
        self.assertNotIn("+", c)
        self.assertNotIn("/", c)


class TestURLs(unittest.TestCase):
    def test_authorization_url(self):
        url = authorization_url(
            "abc123", "legacytune://callback",
            "user-read-private user-modify-playback-state",
            "state42", pkce_challenge("v" * 64),
        )
        parsed = urllib.parse.urlparse(url)
        params = urllib.parse.parse_qs(parsed.query)
        self.assertEqual(parsed.netloc, "accounts.spotify.com")
        self.assertEqual(params["response_type"], ["code"])
        self.assertEqual(params["redirect_uri"], ["legacytune://callback"])
        self.assertEqual(params["code_challenge_method"], ["S256"])
        self.assertNotIn("client_secret", params)

    def test_doh_urls(self):
        self.assertEqual(
            doh_url("cloudflare", "api.spotify.com"),
            "https://cloudflare-dns.com/dns-query?name=api.spotify.com&type=A",
        )
        self.assertEqual(
            doh_url("google", "api.spotify.com"),
            "https://dns.google/resolve?name=api.spotify.com&type=A",
        )
        self.assertIsNone(doh_url("off", "api.spotify.com"))
        self.assertIsNone(doh_url("custom", "api.spotify.com", "http://insecure.example/dns"))
        self.assertEqual(
            doh_url("custom", "api.spotify.com", "https://dns.example/dns-query?x=1"),
            "https://dns.example/dns-query?x=1&name=api.spotify.com&type=A",
        )


if __name__ == "__main__":
    unittest.main()
