# Install

From a fresh machine to the assistant on your phone, with Docker. To work
on the code itself, see [Develop](#9-develop-without-docker).

1. [Install in one command](#1-install-in-one-command)
2. [Phone access](#2-phone-access)
3. [Google Calendar and Gmail (optional)](#3-google-calendar-and-gmail-optional)
4. [Add a person to the household](#4-add-a-person-to-the-household)
5. [Everyday commands](#5-everyday-commands)
6. [Update](#6-update)
7. [Backups](#7-backups)
8. [Move to another machine](#8-move-to-another-machine)
9. [Develop (without Docker)](#9-develop-without-docker)
10. [Troubleshooting](#10-troubleshooting)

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

`make setup` (the script `deploy/setup.sh`):

1. checks Docker;
2. creates `.env` (mode 600) and asks what is missing: your Claude key
   (hidden while typed), your Tailscale login and your first name. You are
   the **owner**;
3. creates the data folder `~/.local/share/assistant` (mode 700);
4. builds and starts three containers (`compose.yaml`):
   - `tailscale`: joins your tailnet as the machine **assistant** and
     publishes the page there only. **Funnel is never on**: the page is
     never on the internet;
   - `app`: the page. It uses the network of the tailscale container: no
     port is opened on the machine;
   - `backup`: a backup every night at 03:30;
5. the first time, prints a **Tailscale link**: open it to add the machine
   "assistant" to your tailnet;
6. prints the address of the page.

Run it again at any time: it only asks what is still missing, and never
replaces a value already in `.env`.

Where things live:

| What | Where | In git? | In the image? |
|---|---|---|---|
| Code | the repository | yes | yes |
| Secrets and settings | `.env` (mode 600) | **never** | **never** (given at start) |
| Data: SQLite, Google token, log, backups | `~/.local/share/assistant/` (mode 700) | **never** | **never** (mounted) |
| Tailscale login of "assistant" | Docker volume `tailscale-state` | no | no |

Other settings in `.env` (defaults are fine): `ASSISTANT_MODEL`
(`claude-haiku-5-5`), `ASSISTANT_EFFORT` (`low`), `ASSISTANT_TIMEZONE`,
`ASSISTANT_LANGUAGE`, `ASSISTANT_CURRENCY`, `ASSISTANT_BACKUP_KEEP` (14).
After a change: `make up`.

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

What they get: their own chat; the household's to-do list (minus your
private tasks, 🔒), recipes, shopping list and budget. Not your calendar or
your email: the Google tools are given to the owner only, in code. See
[HOUSEHOLD.md](HOUSEHOLD.md).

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

- The database is copied with SQLite's own backup (consistent even while
  the page writes) and checked (`integrity_check`) before the archive is
  written.
- The last 14 are kept (`ASSISTANT_BACKUP_KEEP`).
- `.env` is **not** in it (API keys): keep a copy of it apart, e.g. in a
  password manager.
- Not encrypted yet: anyone who can read these files can read the data.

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

It stops the page, checks the archive first (only the expected files, no
path tricks, an intact database), asks for confirmation, keeps the current
database as `assistant.db.before-restore-...` (to go back if it was the
wrong file), then starts the page again.

## 8. Move to another machine

On the new machine, with a backup taken from the old one:

```bash
git clone git@github.com:Echo24h/Assistant.git && cd Assistant
make setup BACKUP=~/assistant-backups/assistant-2026-12-01-0330.tar.gz
```

Then on the old machine: `make down`, and remove the old machine
"assistant" in the Tailscale admin console, so that the new one gets the
name (and the phone the same address).

## 9. Develop (without Docker)

To change the code, run the tests and the page on your computer:

```bash
make install    # .venv, dependencies, .env (never overwritten), a git hook
                # that refuses commits containing secrets (needs gitleaks)
make test       # fake clients: no key, no network, no cost
make dev        # the page on http://127.0.0.1:8765, as the owner, no Tailscale
```

## 10. Troubleshooting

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
