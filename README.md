# assistant

A personal AI agent for a household, written from scratch in Python on the
Claude API: calendar, email (read-only), to-do list, recipes, shopping list
and shared budget, from a private web page on the phone.

The agent loop is written by hand (no agent framework) so that every step
is visible, and the safety rules are enforced in code, not in the prompt.

## What it does

- **Chat with the agent** (costs tokens): "add the dentist on Thursday at
  2pm", "suggest a dish with zucchini, then keep it", "add the lasagna to the
  shopping list for 4", "I paid 80 CHF of groceries", "who owes whom?".
- **Tabs without the model** (0 tokens, instant): Tasks, Recipes, Shopping
  (grouped by shop aisle), Budget.
- **Household**: each person has their own chat; tasks (except private
  ones), recipes, shopping list and budget are shared; the calendar and
  Gmail stay with their owner. See [docs/HOUSEHOLD.md](docs/HOUSEHOLD.md).

## How it is built

- **Agent loop** (`agent/loop.py`): the model calls tools, reads the results
  and continues until done; refusals, errors and a step limit are handled.
- **Tools**: one module per domain, an explicit allowlist. Tools that change
  something ask the user (✅ / ❌), and the question shows exactly what will
  run; those tools are *strict* (the API enforces their schema).
- **Small budget**: Haiku with low effort, prompt caching (from the second
  request, the ~6,000 tokens of tools and prompt cost ~10%), the cost of
  each message shown in dollars. A message costs a fraction of a cent.
- **Data**: SQLite with numbered migrations, money in integer cents, a
  strict product catalog written by hand (`assistant/data/products.toml`).
- **Deployment**: Docker Compose with a Tailscale container: the page is
  reachable only from my own devices, with no port opened.

## Safety

An agent that reads email reads text written by strangers. It must never
combine private data, untrusted content and a way to send data out (the
"lethal trifecta"), so it gets no way out:

- no tool sends email or browses the web; Gmail is read-only and email
  content is marked untrusted and never logged;
- calendar events never get guests (a guest receives an email) and every
  change asks for confirmation;
- recipe import by link is a click in the page, not a tool of the model,
  and is protected against SSRF;
- only the Tailscale logins of the household get in; private tasks are
  filtered in every SQL query; the Google tools go to the owner only;
- no secret or personal data in this repository or in the image; a git
  hook (gitleaks) refuses commits containing keys.

## Install

```bash
git clone git@github.com:Echo24h/Assistant.git && cd Assistant
make setup
```

One command, with Docker: it asks for a Claude API key and your Tailscale
login, then starts everything. Full guide (accounts, optional Google, a
second person, backups, moving to another machine, a home server):
[docs/INSTALL.md](docs/INSTALL.md).

## Commands

```bash
make help       # all commands; each one is a line of the Makefile
make logs       # what the containers print
make chat       # chat in the terminal
make backup     # a backup now (one is made every night)
make update     # latest code, rebuilt and restarted, data kept
make test       # tests with fake clients: no API key, no cost
```

## Code map

```
assistant/
  services/   data and Google, no AI, no web: db.py + migrations/, one
              module per domain (tasks, products, recipes, shopping,
              finances, bugs), household.py (what one person can see),
              recipe_import.py and google/ (with the Claude API in
              agent/, the only network access)
  agent/      loop.py (the agent loop), tools/ (one module per domain;
              __init__.py = allowlist, confirmation, strict tools)
  web/        server.py (identity, CSRF, sessions), one API per tab, static/
  app.py      assembles services + agent for cli.py and web/
  backup.py, pricing.py, config.py
deploy/       setup.sh (make setup), tailscale-serve.json
```

## Status

- [x] Agent loop; tasks, calendar (with confirmation), Gmail read-only, brief
- [x] Phone page through Tailscale; household with private tasks
- [x] Recipes, shopping list, product catalog, shared budget
- [x] Prompt caching, cost per message, bug reports, nightly backups, Docker
- [ ] Measured evaluation on synthetic emails (triage, extraction,
      prompt-injection resistance)
