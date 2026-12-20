# شعــلــه · SHUELA Education

Arabic-first (RTL) learning platform: a student app (Android/iOS) and an admin app (Android/iOS/Web) on one API.

```
server/              API (TypeScript, zero runtime deps, node:sqlite) + tests
packages/shuela_ui/  shared Flutter design system
apps/student/        student app
apps/admin/          admin app
contracts/           ui_catalog.json — every editable text, token and rule
brand/               logo + icon generator
docs/                architecture, owner inputs
```

Run the API locally: `cd server && npm ci && npm test && SHUELA_DATA=./.data SHUELA_ENV=dev npm start`

Run an app: `cd apps/student && flutter run --dart-define=SHUELA_API=https://<host>:19443`

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
