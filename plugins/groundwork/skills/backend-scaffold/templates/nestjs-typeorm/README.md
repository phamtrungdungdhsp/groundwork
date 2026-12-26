# __TITLE__

A NestJS service (TypeORM + PostgreSQL), organized in five layers: see [ARCHITECTURE.md](ARCHITECTURE.md).

## Run

```bash
npm install
cp .env.example .env        # then set DATABASE_URL to a PostgreSQL database
set -a; . ./.env; set +a
npm run build && npm start
curl http://localhost:3000/health   # {"status":"ok"}
```

Settings (environment variables):

- `DATABASE_URL` (required): PostgreSQL connection string.
- `PORT` (default `3000`): port to listen on.
- `RUN_MIGRATIONS` (default `true`): connect and apply the migrations in
  `src/infrastructure/database/migrations/` at start; the service exits with an error if that fails.
  With `false` it starts without waiting for the database and connects in the background.

## Check

```bash
npm test             # compiles, then runs every *.test.ts with node:test
npm run lint         # eslint, then the layer check and its negative test
npm run lint:layers  # only the layer check and its negative test
```

The project is ESM (`"type": "module"`, NestJS 12): relative imports end in `.js`.
