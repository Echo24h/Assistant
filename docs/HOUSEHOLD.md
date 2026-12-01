# Household mode

The assistant is shared by the people who live together. Each person has
their own chat with the agent; the household shares the to-do list,
recipes, shopping list and budget. The calendar and Gmail stay with their
owner. To add a person: [INSTALL.md, section 4](INSTALL.md#4-add-a-person-to-the-household).

## Who is who

- The household is `ASSISTANT_WEB_USERS` in `.env` (`login=name`,
  comma-separated); the database follows it at start. Nobody is ever
  deleted from the database: tasks and expenses refer to them.
- **The first person is the owner**: the Google account of `make login`
  is theirs, and the terminal (`make chat`) acts in their name.
- Each request is identified by Tailscale (`Tailscale-User-Login` header).
  A login that is not in the list gets HTTP 403.
- The others use Tailscale **machine sharing**: they keep their own
  Tailscale account and see only the machine "assistant".

## Who sees what

| | Owner | Other person |
|---|---|---|
| Own chat with the agent | ✅ | ✅ |
| To-do list | shared tasks + own 🔒 tasks | shared tasks + own 🔒 tasks |
| Recipes, shopping list, budget | ✅ shared | ✅ shared |
| Google Calendar, Gmail (read-only) | ✅ | ❌ |

- **Tasks are shared by default.** A 🔒 task (the toggle in the Tasks tab,
  or "private" in the chat, e.g. a surprise for the other person) is
  invisible to the others and cannot be changed by them, even with its id:
  the filter is in every SQL query (`services/tasks.py`).
- **Google is owner-only, in code**: only the owner's agent gets the
  calendar and Gmail tools (`web/server.py`, `App.session`); the others'
  agent does not know they exist.

## What you can do

**In the chat** (the agent, costs tokens), for example:

- "Ajoute payer le loyer pour le 1er, urgent"
- "Propose-moi un plat avec des courgettes", then "garde-la"
- "Dans les lasagnes, remplace le bœuf par des lentilles"
- "Ajoute les lasagnes aux courses pour 4"
- "J'ai payé 80 CHF de courses" / "Elle m'a remboursé 45 CHF"
- "Qui doit combien ?"

When the agent wants to change something that matters (calendar, a
recipe, an expense, deleting a task), it asks with ✅ / ❌ and shows exactly
what it will save.

**In the tabs** (no model, 0 tokens):

- **Tâches**: add, tick, priority (tap the badge), 👥 / 🔒.
- **Recettes**: import from a link, write or ✏️ edit one (rows of quantity,
  unit, product), send it to the shopping list for N people.
- **Courses**: add a product; the list is grouped by aisle in the shop's
  order; tick in the shop, then remove what is ticked.
- **Budget**: who owes whom, add an expense, the month's expenses and
  totals per category.

**Report a bug**: the 🐞 button (any tab) or "signale un bug : …" in the
chat. The report keeps the tab, the last error, the code version and, if
wanted, the last chat messages and a screenshot (shrunk and re-encoded in
the browser, which drops metadata such as GPS position). It stays on the
server; the owner reads it with `make bugs` and closes it with
`make bugs ARGS="fix 3"`.

## How shared data works

- **Products** (strict): ingredients and shopping items must be products of
  `assistant/data/products.toml`, written by the developer (stable key,
  a name per language, aisle, aliases). A name is matched ignoring case,
  accents and simple plurals; anything else is refused with close names as
  suggestions, never guessed. A missing product can be requested from the
  page or the chat; the developer sees the requests with `make products`.
  A recipe imported from a link keeps its unknown ingredients as text at
  the end of the steps.
- **Shopping list**: a recipe is scaled to the number of people, and the
  same product with the same unit, not yet ticked, is added up. Units are a
  closed list (g, ml, teaspoon, tablespoon, pieces; kg and l are converted)
  so that quantities can be added. Tap water never goes on the list.
- **Expenses**: each expense has a payer and shares that add up to the
  amount, in integer cents. *Equal* splits it between everyone (a cent left
  over goes to the payer); *for the other* puts it all on the other person,
  which is also how a repayment is recorded. Balance = what you paid − your
  shares; "who owes whom" works for any number of people.

## Limits

- Everyone can change and delete shared data: it is made for people who
  trust each other.
- No bank connection: expenses are entered by hand.
- Only the owner can connect a Google account.
