# Infrastructure

- `../render.yaml`: the server on Render. The database is on Neon.
- `check_server.py`: checks a deployed server with a made-up account, then deletes it.
- `backup.sh`: saves a copy of the database on this computer, or restores one into an empty database.

Setup steps: `../docs/release/OWNER_CHECKLIST.md`. Development uses Docker Compose for PostgreSQL.
