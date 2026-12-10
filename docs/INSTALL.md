# Install

From a fresh machine to the assistant on your phone, with Docker. To work
on the code itself, see [Develop](#10-develop-without-docker).

1. [Install in one command](#1-install-in-one-command)
2. [Phone access](#2-phone-access)
3. [Google Calendar and Gmail (optional)](#3-google-calendar-and-gmail-optional)
4. [Add a person to the household](#4-add-a-person-to-the-household)
5. [Everyday commands](#5-everyday-commands)
6. [Update](#6-update)
7. [Backups](#7-backups)
8. [Move to another machine](#8-move-to-another-machine)
9. [Home server](#9-home-server)
10. [Develop (without Docker)](#10-develop-without-docker)
11. [Troubleshooting](#11-troubleshooting)

## 1. Install in one command

You need: Linux (Debian, Ubuntu, Raspberry Pi OS...) or macOS, with git,
make and [Docker](https://docs.docker.com/engine/install/) (on Debian or
Ubuntu: `curl -fsSL https://get.docker.com | sh`). And two accounts:

- **Claude**: at [console.anthropic.com](https://console.anthropic.com), buy a
  few dollars of credits (5 $ last a long time with Haiku), set a monthly
  limit, and create an API key.
- **[Tailscale](https://tailscale.com)** (free): in its
  [admin console](https://login.tailscale.com/admin/dns), turn on
  **MagicDNS** and **HTTPS certificates**. Install the Tailscale app on your
  phone and sign in.

Then:

```bash
git clone git@github.com:Echo24h/Assistant.git && cd Assistant
make setup
```

It asks for your Claude key (hidden while typed), your Tailscale login and
your first name (you are the **owner**), then starts three containers
(`compose.yaml`): `tailscale` (the machine **assistant** on your tailnet;
Funnel is never on, the page is never on the internet), `app` (the page,
inside the tailscale container's network: no port opened) and `backup`
(every night at 03:30). The first time, **open the Tailscale link it
prints**. It ends with the address of the page.

Run it again at any time: it only asks what is missing and never replaces
a value already in `.env`.

Where things live:

| What | Where | In git? | In the image? |
|---|---|---|---|
| Code | the repository | yes | yes |
| Secrets and settings | `.env` (mode 600) | **never** | **never** (given at start) |
| Data: SQLite, Google token, log, backups | `~/.local/share/assistant/` (mode 700) | **never** | **never** (mounted) |
| Tailscale login of "assistant" | Docker volume `tailscale-state` | no | no |

The other settings of `.env` have defaults that are fine (model, effort,
time zone, language, currency, backups kept, data folder): see
`.env.example`. After a change: `make up`.

## 2. Phone access

Open `https://assistant.<your-tailnet>.ts.net` on the phone (Tailscale on),
then *Share* → *Add to Home Screen*. The address stays the same if the
assistant moves to another machine: it is the name of the container on
your tailnet, not of the computer.

Only the logins listed in `ASSISTANT_WEB_USERS` get in (Tailscale tells the
app who is asking); anyone else gets HTTP 403.

## 3. Google Calendar and Gmail (optional)

Without it, the calendar and email tools are simply off. One Google OAuth
client serves both. In [console.cloud.google.com](https://console.cloud.google.com):

1. Create a project (e.g. "Assistant").
2. *APIs & Services* → *Library*: enable **Google Calendar API** and
   **Gmail API**.
3. *Google Auth Platform*:
   - *Branding*: app name and your email;
   - *Audience*: **External**, and add your own Google account as a **test
     user**. Then **publish the app (*In production*)**, otherwise Google
     ends the login every 7 days (it stays usable by you only);
   - *Data access*: only these two scopes:
     - `https://www.googleapis.com/auth/calendar.events` (events only: it
       cannot share your calendar);
     - `https://www.googleapis.com/auth/gmail.readonly` (never send).
4. *Clients* → *Create client* → **Desktop app**. Put the id and the secret
   in `.env` (`GOOGLE_CLIENT_ID=...`, `GOOGLE_CLIENT_SECRET=GOCSPX-...`).
   Do not keep the downloaded JSON file in the repository.
5. Connect, **on the machine where you have a browser**:

   ```bash
   make login
   ```

   Open the printed link, accept (Google warns the app is not verified: it
   is yours, *Continue*). Google sends the browser back to
   `localhost:8090`, which Docker forwards to the container; the token is
   saved in the data folder (mode 600) and the page restarts with it.

   **On a server without a browser**, forward that port from your PC first,
   then run `make login` on the server and open the link on the PC:

   ```bash
   ssh -L 8090:localhost:8090 assistant-server   # from the PC, keep it open
   ```

## 4. Add a person to the household

The other person keeps **their own** Tailscale account and sees **only**
the machine "assistant" (Tailscale *machine sharing*), not your devices.

1. They install Tailscale on their phone and create an account.
2. In the [admin console](https://login.tailscale.com/admin/machines), on
   the machine **assistant**: *⋯* → *Share…* → send them the link; they
   accept it in their Tailscale app.
3. Add their login to `.env` (you stay first, the owner), then `make up`:

   ```
   ASSISTANT_WEB_USERS=you@gmail.com=You,them@gmail.com=Them
   ```

Who sees what: [HOUSEHOLD.md](HOUSEHOLD.md).

## 5. Everyday commands

`make help` lists them; each one is a line of the `Makefile`.

```bash
make logs       # what the containers print (Tailscale link, errors)
make chat       # chat in the terminal
make brief      # morning brief
make bugs       # bugs reported with 🐞 (close one: make bugs ARGS="fix 3")
make products   # product requests (make products ARGS="done 3")
make down       # stop everything (data and Tailscale login stay)
make up         # start again, or apply a change of .env
```

## 6. Update

```bash
make update     # git pull, rebuild, restart; the data is kept
```

The database upgrades itself on start (new tables, new columns), without
losing data. Reload the page on the phone.

## 7. Backups

The `backup` container writes one file every night at 03:30, in
`~/.local/share/assistant/backups/` (mode 600, folder 700):

```
assistant-2026-12-01-0330.tar.gz   ->  assistant.db, token.json, tool_calls.jsonl
```

The database copy is consistent even while the page writes, and checked
before the archive is written. The last 14 are kept. **`.env` is not in
it** (API keys): keep a copy of it apart, e.g. in a password manager. Not
encrypted yet: whoever can read these files can read the data.

```bash
make backup     # one now
make backups    # the list
```

These copies are on the same machine: they protect against mistakes (a
deleted recipe), **not** against losing the machine. From time to time,
**take them to your PC** (`assistant-server` = the machine's name on your
tailnet, with Tailscale SSH or plain SSH):

```bash
rsync -av assistant-server:.local/share/assistant/backups/ ~/assistant-backups/
```

**Restore** (try it once, before you need it):

```bash
make restore FILE=~/assistant-backups/assistant-2026-12-01-0330.tar.gz
```

It stops the page, checks the archive first (expected files only, an intact
database), asks, keeps the current database as
`assistant.db.before-restore-...` (to go back), and starts the page again.

## 8. Move to another machine

1. On the old machine: `make backup`, then copy the newest file of
   `~/.local/share/assistant/backups/` **and `.env`** to the new machine.
2. Still on the old one: `make down`, then remove the machine "assistant"
   in the [Tailscale admin console](https://login.tailscale.com/admin/machines).
   Do it **before** the next step: the new machine can then take the name
   "assistant", and the phone keeps the same address.
3. On the new machine (with the copied `.env` in the folder, nothing is
   asked again):

   ```bash
   git clone git@github.com:Echo24h/Assistant.git && cd Assistant
   cp ~/.env .   # the copied .env
   make setup BACKUP=~/assistant-2026-12-01-0330.tar.gz
   ```

## 9. Home server

Any computer that stays on can host it: an old laptop, a mini PC, a
Raspberry Pi. A small one is enough (the model runs at Anthropic, not on
the server); a few watts at idle. The data stays at home.

**Before**: put the Google app *In production* (section 3), otherwise
`make login` is needed every 7 days on the server.

1. **Install Debian** (or Ubuntu Server) from a USB stick. In the installer:
   no desktop needed (unless you also want to use the machine as a PC),
   no *SSH server* (Tailscale SSH replaces it). Plug it into the router with
   a cable rather than Wi-Fi.
2. **Prepare it**, at the machine:

   ```bash
   sudo apt-get update && sudo apt-get install -y git make
   git clone https://github.com/Echo24h/Assistant.git && cd Assistant
   make server
   ```

   `make server` (`deploy/server.sh`): automatic security updates, a swap
   file if memory is small, no sleep, and on a laptop: keeps running with
   the lid closed and stops charging at 80% (a battery always at 100% wears
   out and can swell). Then Docker, and Tailscale on the host **with
   Tailscale SSH**. Open the Tailscale link it prints: the machine joins
   your tailnet as `assistant-server`. Restart it once.
3. **From your PC**, check that you get in: `ssh <your-user>@assistant-server`.
   No port is opened on your router: the server is reachable from your own
   devices only.
4. **Bring your data** (section 8, with these names). On the PC:

   ```bash
   make backup
   scp .env "$(ls -t ~/.local/share/assistant/backups/*.tar.gz | head -1)" <your-user>@assistant-server:~
   make down
   docker volume rm assistant_tailscale-state   # the PC forgets the "assistant" login
   ```

   Remove the machine **assistant** in the
   [Tailscale admin console](https://login.tailscale.com/admin/machines),
   then on the server (`ssh <your-user>@assistant-server`):

   ```bash
   cd Assistant && mv ~/.env .
   make setup BACKUP=~/assistant-....tar.gz   # the file you copied
   ```

   Open the Tailscale link: the page is back at the same address. Share the
   new machine "assistant" again with the other people (section 4).

The backups are then on the server: take them to your PC from time to time
(section 7).

## 10. Develop (without Docker)

To change the code, run the tests and the page on your computer:

```bash
make install    # .venv, dependencies, .env (never overwritten), a git hook
                # that refuses commits containing secrets (needs gitleaks)
make test       # fake clients: no key, no network, no cost
make dev        # the page on http://127.0.0.1:8765, as the owner, no Tailscale
```

## 11. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `make setup` waits for Tailscale | the link to open is in `make logs` (container `tailscale`) |
| Page answers **403** | your Tailscale login is not in `ASSISTANT_WEB_USERS` (`make up` after a change) |
| Phone cannot connect | Tailscale off on the phone, or the containers stopped (`make up`, `make logs`) |
| No `https://` address | HTTPS certificates are off in the Tailscale admin console |
| `(Google off: run make login first)` in `make logs` | no token yet, or it expired (7 days while the Google app is in *Testing*): `make login` |
| `Invalid or missing ANTHROPIC_API_KEY` | key missing or wrong in `.env`, then `make up` |
| `API error 400 ... credit balance` | no credits left in the Anthropic console |
| Page looks old after an update | reload without cache (Ctrl+Shift+R; on iPhone close and reopen the tab) |
