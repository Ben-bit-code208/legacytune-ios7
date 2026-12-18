# LegacyTune pair server (local login only)

A tiny Python-standard-library server (no dependencies) that gives
LegacyTune a device-pair style login on top of Spotify's official
Authorization Code + PKCE flow, using **your own** Spotify Client ID.
No client secret, no third-party client ID, nothing stored on disk:
tokens exist only in RAM, are handed to the app exactly once, and the
session then deletes itself (10 minute TTL).

Spotify's own device-pair flow is only enabled for Spotify's TV apps,
not for apps registered in the Developer Dashboard, so this server
recreates the pattern locally: the app shows a code, you approve in a
normal browser, the app polls this server and picks up the tokens.

## Run it

```sh
python3 pair-server/pair_server.py
# optional: --port 8765 --client-id YOUR_CLIENT_ID
# optional: --redirect-uri http://127.0.0.1:8765/callback
```

Then in LegacyTune > Settings:

1. Paste your Spotify Client ID.
2. Set **Pair server** to `http://<LAN-IP-of-this-machine>:8765`
   (e.g. `http://192.168.1.10:8765`).
3. Tap **Pair login (local server)**. The app shows an 8-character
   code and starts polling.
4. On your computer/phone browser open
   `http://<LAN-IP>:8765/pair/<CODE>` and follow the Spotify login link.
5. After approval the app logs in automatically. **Stop the server**
   (Ctrl+C); it is only needed for the login itself.

## Redirect URI: register it exactly

Spotify only redirects to URIs registered verbatim in your app in the
[Spotify Developer Dashboard](https://developer.spotify.com/dashboard).
The redirect URI this server uses is:

```
http://<host-you-open-the-pair-page-on>:8765/callback
```

Register exactly that string. Two practical setups:

- **Browser on the same machine as the server (recommended):** open
  `http://127.0.0.1:8765/pair/<CODE>`, register
  `http://127.0.0.1:8765/callback`, and start the server with
  `--redirect-uri http://127.0.0.1:8765/callback` so the value is
  pinned regardless of how the page was reached. The iPhone still
  polls via the LAN IP. Loopback HTTP is the one plain-HTTP form
  Spotify accepts for redirect URIs.
- **Browser on another LAN device:** open
  `http://<LAN-IP>:8765/pair/<CODE>` and register
  `http://<LAN-IP>:8765/callback`. Note Spotify may reject plain-HTTP
  redirect URIs that are not loopback; if the Dashboard refuses it,
  use the loopback setup above instead of working around it.

The classic in-app redirect login keeps working too; its redirect URI
is `legacytune://callback`. You can register both URIs in the
Dashboard.

## Safety

- **LAN only.** Never port-forward this server or expose it to the
  internet. Anyone who can reach it while it runs could try to pair
  their own login into your app session; the short TTL and one-time
  token delivery limit the window, but the real protection is: run it
  briefly, on your own network, then stop it.
- Tokens are kept in RAM only and delivered once; logs never contain
  codes or tokens (query strings are not logged).
- Only your own Client ID is used. Never enter or commit a client
  secret; PKCE makes it unnecessary.

## Why not GitHub Pages?

GitHub Pages is static hosting: it could serve a callback page that
*displays* the authorization code for manual copy-paste, but it cannot
exchange the code for tokens (that needs a POST with the PKCE verifier
kept server-side) and it cannot hold pair sessions for polling. A
pair flow needs a tiny backend; running it locally for the minute of
the login is the free, no-account way to have one.

## Endpoints

| Route | Purpose |
|---|---|
| `POST /pair/start` | JSON `{client_id, scope}` -> `{user_code, device_code, expires_in, interval, pair_path}` |
| `GET /pair/<user_code>` | HTML page linking to Spotify authorize (PKCE S256) |
| `GET /callback?code=...&state=...` | Spotify redirect; exchanges code for tokens |
| `POST /pair/poll` | JSON `{device_code}` -> `pending` / `ready`+tokens (once) / `expired` / `error` |

Maintainer: Ben-bit-code208. Not affiliated with Spotify.
