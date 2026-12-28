# The FamilyMed server

One package with everything: database, API, the model that reads prescriptions, and daily backups. It runs on the owner's PC now and can move to a rented server without changing the app's code.

| Part | What it does | Reachable from |
|---|---|---|
| `db` | PostgreSQL 17 | Only the other parts |
| `api` | FamilyMed's API; updates the tables and loads the medicine list at start | This computer, port 18080 |
| `reader` | llama.cpp with an open vision model. No internet access, saves no photos | Only the API |
| `backup` | A checked copy every day, kept 14 days | Only the database |
| `https` | Caddy, for a rented server with a domain | Off unless asked for |

Private things live outside this public repository, in `../../../server/`: `server.env` (settings and passwords), `models/`, `backups/`. Never commit them.

## Daily use
```
infra/server/fm up        start, or rebuild after a change
infra/server/fm status    health and memory
infra/server/fm logs api
infra/server/fm backup    save a copy now
infra/server/fm down      stop; the database stays
```
Everything starts again by itself after a restart of the PC.

## Change the reading model
Put the model and its `mmproj` file (GGUF) in `models/`, change `READER_MODEL` and `READER_VISION` in `server.env`, then run `fm up`. An empty `READER_URL=` turns reading off, and the app uses the phone's reader.

Every name and dose from this reader is shown as a question (`backend/app/prescriptions/own_reader.py`). Relax that only with measured accuracy.

## Move to a rented server
1. Get a Linux server with Docker, at least 8 GB memory, and a domain that points to it.
2. Copy the repository, `server.env` and `models/`. Set the new folders in `server.env`, `FAMILYMED_ENV=production` and `DOMAIN=api.example.com`.
3. On the PC: `fm backup`, then stop the API so that nothing new is written. Copy the newest file from `backups/`.
4. On the new server: start only the database, load the copy, then start the rest. `restore` refuses a database that already has data.
   ```
   docker compose --env-file ../../../server/server.env up -d db backup
   ./fm restore /path/to/familymed-….dump
   docker compose --env-file ../../../server/server.env --profile public up -d --build
   ```
5. Run `python3 infra/check_server.py https://api.example.com`, then build the app with the new address.

Steps 3 and 4 were rehearsed on this PC on 2026-12-28: every table matched.

Keep `JWT_SECRET` the same, or everybody has to sign in again.

## Before real users
- Backups are on the same PC as the database. Keep a second, encrypted copy elsewhere.
- Photos and health records are on this PC's disk. Check that the disk is encrypted.
- A home PC stops with a power cut or an internet failure. Good for building and testing, not for a public launch.
