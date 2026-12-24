# Several media servers

Live classes spread themselves over the servers listed in `/control/media-servers`. Nobody chooses:
the choice is made when the class is opened (`MediaServerAllocator::assign`).

## Rules

1. A class holds one place per enrolled student who may enter it, before anyone joins.
2. Among the servers already in use, the one with the fewest free places that still fits the class.
3. Otherwise an empty server (the smallest that fits).
4. No room anywhere: the server with the most free places, and a `servers_full` alert. A class is
   never refused.
5. The whole class stays on its server until it ends; ending it, or an empty room, frees the places.
6. No server listed, or all of them stopped: the default server (`LIVEKIT_URL`).

## When a server stops

It is checked every minute, and whenever someone asks for a pass (at most every 5 seconds). After one
missed answer it gets no new class. After 3 missed answers over at least 30 seconds it is down: the
next pass asked by someone of its classes moves the class to another server, and the apps rejoin by
themselves. LiveKit's own reconnection lasts about 40 seconds, so expect 40 to 90 seconds of
interruption.

Known limit: if our API cannot reach a server that the students still reach, for more than 30 seconds,
people who enter during that time are sent to another server than those already in the class.

## Adding a server

1. Install LiveKit on it (`deploy-livekit.md`) with its own API key and secret, never those of
   another server.
2. In its `livekit.yaml`, send webhooks to us, signed with that same key:

   ```yaml
   webhook:
     api_key: <the server's API key>
     urls:
       - https://pindofuture.com/api/v1/webhooks/livekit
   ```

3. Add it in `/control/media-servers` with its capacity. Leave "recording" off unless LiveKit Egress
   runs on it: without it the teacher's device records.
4. Press "فحص الآن". A server that does not answer is kept but gets no class.

Pausing a server lets its running classes finish and sends no new one: use it before maintenance.

## Balance and alerts

`pindo:scan-live-alerts` (every minute) checks the servers, frees the places of finished classes,
keeps the day's highest numbers (`media_server_daily_stats`, Algerian days) and warns:

- `servers_near_full`: the places held reach the level set in `/control/settings` (80% by default),
  counted on all the servers that take classes. One full server is normal: they are filled one by one.
- `server_down`: a server stopped answering.
- `servers_full`: a class was opened that no server had room for.

An alert closed by hand stays closed for an hour even if the problem lasts.
