# Waiting on the owner (nothing here is faked in the meantime)

| Item | Effect until provided | Where to set it |
|---|---|---|
| Domain + TLS certificate (e.g. `api.shuela…`) | The apps use the server IP with a pinned private CA. On iOS, video won't play until a real certificate is in place. | Server env `SHUELA_PUBLIC_URL` / `SHUELA_TLS_*`, then rebuild the apps with `--dart-define=SHUELA_API=…` |
| Mail provider (HTTP API) | Email verification is turned off automatically, and verification and reset codes stay in the outbox | Admin → Settings → Advanced → Mail & Google |
| Google sign-in: enable Google in Firebase Authentication, add the signing SHA-1/SHA-256, download `google-services.json` again | The Google button is hidden | Admin → Settings → Phone notifications → Upload a Firebase file |
| Farouq AI key | Set on 21-12 (DeepSeek, `deepseek-chat`) | Admin → Settings → Advanced → Farouq's AI |
| Transfer details for Qutaibi, the local networks, Western Union / MoneyGram | They appear with their logos, without details or receipt upload | Admin → Payment |
| Firebase service-account key (Project settings → Service accounts → Generate new private key) | Nothing reaches a closed app; an open app asks every 15 s | Admin → Settings → Phone notifications → Upload a Firebase file |
| `site/c` uploaded to shuala.wuaze.com as `/c/` | Certificate QR codes lead to a missing page | The site's file manager |
| Apple developer account | iOS builds are compiled in CI but not distributed | GitHub Secrets |
| Final legal texts (terms and privacy) | Default texts are shown | Control centre → Pages |

## Last steps before the public launch (owner's order, 21-12)

During testing, accounts open without any verification. Do these together at the end, right before release:

1. Turn verification back on: remove `SHUELA_SKIP_VERIFICATION=1` from the server env and restart the service.
2. Configure the mail provider so verification and reset codes are actually sent.
3. Upload the Firebase service-account key if it is still missing.
4. Point the domain + real TLS certificate at the server, then rebuild the apps with the new `SHUELA_API`.
