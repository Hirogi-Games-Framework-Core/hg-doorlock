# hg-doorlock

Persistent, job-restricted door locks for FXServer, built on `hg-lib` (callbacks/notifications) and `hgpostgresql` (persistence).

## Setup

```
ensure hg-lib
ensure hgpostgresql
ensure hg-doorlock
```

The `doors` table is created automatically on first start. Grant admins the door commands via ACE:

```
add_ace group.admin command.adddoor allow
add_ace group.admin command.removedoor allow
```

## Usage

- Stand in front of a door and look at it, then `/adddoor <name> [job1,job2,...]` — registers the targeted door object, locked, optionally restricted to the listed jobs (job comes from `hg-core`'s player data when that resource is running; doors with no job list are toggleable by anyone).
- Walk up to a registered door and press **E** to lock/unlock. State changes broadcast to everyone and persist across restarts.
- `/removedoor <name>` — unregisters and unlocks the door.

## How it works

- **Server** caches all doors in memory, authorizes every toggle (including a server-side distance check), persists changes with `PostgreSQL.update`, and broadcasts deltas.
- **Client** registers each door with the native door system (`AddDoorToSystem` / `DoorSystemSetDoorState`), shows a help prompt near the closest registered door, and resolves `/adddoor` targeting via a forward raycast against objects.
- Late joiners fetch the full door list through `lib.callback.await('hg-doorlock:getDoors')`.

## Schema

```sql
doors (
  id SERIAL PRIMARY KEY,
  name VARCHAR(64) UNIQUE NOT NULL,
  model BIGINT NOT NULL,
  coords JSONB NOT NULL,
  locked BOOLEAN NOT NULL DEFAULT true,
  jobs JSONB NOT NULL DEFAULT '[]'
)
```
