# Waiting on the owner (nothing here is faked in the meantime)

| Item | Effect until provided | Where to set it |
|---|---|---|
| Domain + TLS certificate (e.g. `api.shuela…`) | The apps use the server IP with a pinned private CA. On iOS, video won't play until a real certificate is in place. | Server env `SHUELA_PUBLIC_URL` / `SHUELA_TLS_*`, then rebuild the apps with `--dart-define=SHUELA_API=…` |
| Mail provider (HTTP API) | Email verification is turned off automatically, and verification and reset codes stay in the outbox | Admin → More → Mail & Google |
| Google sign-in client IDs | The Google button is hidden | Admin → More → Mail & Google |
| Farouq AI key | Set on 21-12 (DeepSeek, `deepseek-chat`) | Admin → More → Farouq |
| Bank and wallet accounts | No payment methods, so purchases can't start | Admin → More → Payment methods |
| Push notifications (FCM / APNs) | Notifications appear inside the app only | Settings key `push` (later) |
| Apple developer account | iOS builds are compiled in CI but not distributed | GitHub Secrets |
| Final legal texts (terms and privacy) | Default texts are shown | Control centre → Pages |

## Last steps before the public launch (owner's order, 21-12)

During testing, accounts open without any verification. Do these together at the end, right before release:

1. Turn verification back on: remove `SHUELA_SKIP_VERIFICATION=1` from the server env and restart the service.
2. Configure the mail provider so verification and reset codes are actually sent.
3. Add Firebase keys (FCM) and enable push notifications.
4. Point the domain + real TLS certificate at the server, then rebuild the apps with the new `SHUELA_API`.
