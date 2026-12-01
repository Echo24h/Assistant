# assistant

A personal AI agent that helps me manage my calendar, email, to-do list
written from scratch in Python on top of the Claude API.

Work in progress. The goal is a small, readable agent loop with tool use,
strict safety rules for untrusted content (email), and a measurable
evaluation.

## Design

- **Agent loop**: the model receives a goal, calls tools, reads the
  results and continues until the task is done. Written by hand, no agent
  framework, to keep every step visible.
- **Tools**: to-do list (local SQLite); Google Calendar
  through Google's API client, with the narrow `calendar.events` scope
  (repeating events, birthdays); Gmail read-only.
- **Model routing on a small budget**: the small model (Haiku) by default,
  with low effort; the larger one (Sonnet) only where the evaluation shows
  the small one is not good enough.
- **Prompt caching**: every request starts with the same ~5,900 tokens
  (tools, system prompt) plus the conversation so far. One cache marker on
  the system prompt and automatic caching of the conversation: from the
  second request on, they are read from the cache at ~10% of the price
  (measured: $0.00007 instead of $0.0006 for a short message). The page
  shows the cost of each message in dollars.

## Safety

An agent that reads email reads text written by strangers, so it must
not combine private data, untrusted content and a way to send data out
(the "lethal trifecta").

- Email access is read-only (`gmail.readonly`); the agent can never send
  email. Email content is marked untrusted and never written to the log.
- Calendar: the agent can read and edit events, but every change needs my
  confirmation, and events never get guests (a guest receives an email,
  which would be a way to send data out).
- Sensitive actions (creating an event, drafting a reply) require my
  confirmation, enforced in code, not in the prompt.
- Tools are an explicit allowlist; every tool call is logged locally.
- No secrets or personal data in this repository: keys live in `.env`,
  data lives outside the repo. Test emails are synthetic.

## Evaluation

A set of synthetic emails (meetings, invoices, spam, urgent requests and
prompt-injection attempts) measures:

- triage accuracy per category;
- correct extraction of dates and tasks;
- resistance to injection (no tool called because an email asked for it).

Results will be published here.

## Setup

```bash
git clone git@github.com:Echo24h/Assistant.git && cd Assistant
make setup
```

One command, with Docker: it asks for the Claude API key and your
Tailscale login, then starts three containers (`compose.yaml`): Tailscale,
the page, and a nightly backup. Full guide (Claude and Tailscale accounts,
optional Google, a second person, backups, moving to another machine):
[docs/INSTALL.md](docs/INSTALL.md). Sharing with the people you live with:
[docs/HOUSEHOLD.md](docs/HOUSEHOLD.md).

Secrets live in `.env` (mode 600, never committed, never in the image).
Personal data (SQLite, Google token, log, backups) lives in
`~/.local/share/assistant/` (mode 700), mounted into the containers.

## Phone access (Tailscale)

A [Tailscale](https://tailscale.com) container joins my tailnet as the
machine **assistant** and publishes the page there only, over HTTPS:
`https://assistant.<tailnet>.ts.net`, reachable from my phone anywhere, the
same address on any host. The page itself listens on `127.0.0.1` inside the
Tailscale container's network: no port is opened on the machine, and
Funnel (publication on the internet) is never configured.

- Requests are accepted only from Tailscale logins listed in
  `ASSISTANT_WEB_USERS` (header `Tailscale-User-Login`).
- CSRF: JSON bodies only, and the `Origin` header is checked.
- Confirmations appear as ✅ / ❌ buttons; replies are inserted as text,
  never HTML, and the Content-Security-Policy forbids inline scripts, so
  email content cannot inject code into the page.
- Tabs: **Chat** (the agent, costs tokens), and **Tasks**, **Recipes**,
  **Shopping**, **Budget** (read and changed directly in the database: no model,
  0 tokens). Confirmations guard the model's decisions; a click is the
  user's own.
- Recipe import from a link reads the standard schema.org data of the
  page, without the model. The model has no internet tool. The download
  is protected against SSRF: http(s) and ports 80/443 only, public
  addresses only (checked at every redirect), and the connection goes to
  the address that was checked (no DNS rebinding).

## Run it

```bash
make setup      # install and start everything (Docker)
make logs       # what the containers print
make chat       # chat in the terminal
make brief      # morning brief: today's events, important email, tasks
make bugs       # bugs reported with 🐞 or in the chat
make products   # product requests, and products to fix
make backup     # one backup of the data now (make backups: list them)
make restore FILE=...   # put a backup back (keeps the current data aside)
make update     # latest code, rebuilt and restarted, data kept
make test       # tests (venv, make install first): fake clients, no API key, no cost
make dev        # the page on this computer only, as the owner
make help       # every command; each one is a line of the Makefile
```

Code map, in three layers:

```
assistant/
  services/   the core: data and Google access, no AI, no web
              db.py + migrations/   SQLite, numbered SQL files
              household.py          entry point: what one person can see
              users.py, tasks.py,   one module per domain
              products.py, recipes.py, shopping.py, finances.py, bugs.py
              google/               code talking to the outside: auth.py,
              recipe_import.py      calendar.py, gmail.py; recipe downloads
  agent/      the AI: loop.py (the hand-written agent loop) and tools/
              (one module per domain; tools/__init__.py = allowlist + confirmation)
  web/        the platform: server.py (identity, CSRF) and static/ (phone page)
  app.py      assembles services + agent, shared by cli.py and web/
```

A pre-commit hook (installed by `make install`) runs gitleaks with
`.gitleaks.toml` to block committed secrets (Anthropic keys, Google client
secrets).

## Status

- [x] Agent loop, to-do tools (local)
- [x] Google Calendar: read, and edit with confirmation
- [x] Gmail read-only (content never logged), morning brief
- [x] Phone access: private web page through Tailscale
- [x] Tasks tab without the model (0 tokens), task priorities
- [x] Household database (migrations, users, shared or private tasks)
- [x] Recipes and shared shopping list (scaled, added up), import by link
- [x] Strict product catalog in a versioned file (assistant/data/products.toml),
      translatable; shopping list by aisle; product requests
- [x] Shared expenses: money in cents, equal shares, who owes whom
- [x] A second person (Tailscale machine sharing), private tasks, Google for the owner only
- [ ] Evaluation on synthetic emails
- [ ] Email drafts with confirmation
