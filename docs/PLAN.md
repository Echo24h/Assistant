# Plan du projet : assistant personnel (agent IA)

Document interne, en français : les décisions et leurs raisons. Ce que fait
le projet et comment l'installer : `README.md` et `docs/`.

## Objectifs

1. **Organiser le foyer** : agenda, mails, tâches, recettes et courses,
   budget partagé, avec ma copine.
2. **Portfolio pour les stages en IA agentique** (Nestlé, Lombard
   Odier...) : montrer que je sais **écrire moi-même la boucle d'un agent**
   (outils, erreurs, sécurité, coûts, évaluation chiffrée), pas seulement
   utiliser Claude Code. Phrase d'entretien : « I've built skills and
   workflows on top of an existing agent, Claude Code. I then wrote my own
   agent loop with the API, to understand what happens underneath. »

## Principes

- **Tout s'explique ligne à ligne** : boucle d'agent écrite à la main, pas
  de framework d'agents, SQL écrit à la main (pas d'ORM), serveur web de la
  bibliothèque standard.
- **Sécurité : la *lethal trifecta*** (Simon Willison). Un agent devient
  dangereux s'il réunit des données privées (mes mails), du contenu écrit
  par des inconnus (ces mêmes mails) et un moyen d'envoyer des données
  dehors. Règle : **l'agent n'a jamais le troisième**.
  - Aucun outil d'envoi de mail ni de navigation web. Gmail en lecture
    seule ; plus tard `gmail.compose` au plus, **jamais `gmail.send`**.
  - Agenda : scope `calendar.events` (pas `calendar`, qui permet de
    partager l'agenda), jamais d'invités, toujours `sendUpdates="none"`
    (un invité reçoit un mail).
  - Contenu des mails marqué non fiable, tronqué, **jamais journalisé**.
  - Actions sensibles : confirmation ✅ / ❌ **imposée dans le code**, et la
    question montre ce qui sera vraiment enregistré.
  - Secrets dans `.env` (600), données dans `~/.local/share/assistant`
    (700) : jamais dans le dépôt ni dans l'image ; gitleaks avant commit.
- **Petit budget** (5 $ de crédits API) : Haiku 5.5 avec l'effort `low` par
  défaut ; Sonnet 5.5 seulement si l'évaluation montre que Haiku ne suffit
  pas. Tests avec de faux clients (gratuits). Quand un schéma d'outil
  change : un vrai petit appel (environ 0,0005 $), car le comptage de
  tokens ne vérifie pas les limites des outils stricts.

## Décisions (et pourquoi)

- **API Google appelée directement**, pas MCP (10.11.2026) : je choisis et
  vérifie les scopes moi-même ; beaucoup de serveurs MCP demandent l'accès
  complet. Le serveur MCP officiel de Google reste une option pour montrer
  MCP en entretien.
- **Téléphone : page web privée via Tailscale** (10.11.2026), pas Telegram
  (il lit les messages des bots) ni Signal (trop complexe). Identité par
  l'en-tête `Tailscale-User-Login` ; CSRF bloqué (JSON obligatoire et
  vérification de `Origin`) ; textes insérés avec `textContent` ; CSP sans
  script en ligne.
- **Onglets sans le modèle** : tâches, recettes, courses, budget lus et
  modifiés directement dans la base (0 token). Les confirmations ne
  concernent que les décisions du modèle ; un clic est déjà une décision.
- **Foyer** (10.11.2026) : base SQLite à migrations numérotées
  (`PRAGMA user_version`), un module par domaine qui reçoit l'utilisateur.
  Tout est commun sauf les tâches 🔒, filtrées dans chaque requête SQL. Le
  propriétaire est le premier de `ASSISTANT_WEB_USERS` : seul son agent a
  Google. Ma copine passe par le **partage de machine** Tailscale (vérifié :
  l'identité est transmise aux utilisateurs d'une machine partagée).
- **Argent en centimes entiers** (0.1 + 0.2 ≠ 0.3 en `float`) ; chaque
  dépense a des parts dont la somme vaut le montant ; un remboursement est
  une dépense « pour l'autre ». Saisie manuelle, pas de connexion bancaire.
- **Courses** : une recette est adaptée au nombre de personnes et
  additionnée à la liste ; **unités fermées** (g, ml, c. à café, c. à
  soupe, pièces) pour que les quantités s'additionnent.
- **Import de recette par lien** : un clic dans la page, pas un outil du
  modèle ; données schema.org lues sans le modèle ; protégé contre le SSRF
  (http(s), ports 80/443, adresses publiques à chaque redirection,
  connexion à l'adresse vérifiée).
- **Catalogue de produits strict** (11.11.2026) : `assistant/data/products.toml`,
  écrit par moi (clé anglaise stable, nom par langue, rayon, alias), sans
  licence tierce. Rien n'est deviné : un nom inconnu est refusé avec des
  suggestions, et on peut demander l'ajout d'un produit. Open Food Facts
  écarté (licence ODbL, qui s'imposerait au fichier dérivé).
- **Outils stricts = outils qui demandent une confirmation** (11.11.2026) :
  l'API limite les outils stricts (20 au plus, taille de grammaire
  limitée) ; les autres arguments sont vérifiés par notre code.
- **Cache des prompts** (11.11.2026) : repère sur le prompt système, cache
  automatique de la conversation ; mesuré environ 8 fois moins cher dès le
  2e message. Coût de chaque message affiché en dollars.
- **Bugs et sauvegardes restent sur le serveur** (01.12.2026) : pas
  d'issue GitHub automatique (ce serait un canal de sortie). Sauvegarde
  chaque nuit, pas encore chiffrée, rapatriée à la main ; restauration en
  une commande, qui garde l'ancienne base de côté.
- **Docker** (01.12.2026) : `make setup` en une commande ; trois conteneurs
  (`tailscale`, `app` dans son réseau sans port ouvert, `backup` sans
  réseau) ; adresse fixe `https://assistant.<tailnet>.ts.net` sur
  n'importe quelle machine. Python 3.11, 3.12 et 3.14 testés.
- **Serveur à la maison** (10.12.2026) : un ThinkPad E14 Gen 4 d'occasion
  (Ryzen 5 PRO 5675U, 6 cœurs, 199 CHF), qui sert aussi de homelab. Les
  données restent chez moi, pas de carte bancaire, quelques watts au repos,
  et la batterie fait onduleur. `make server` : mises à jour automatiques,
  jamais de veille, couvercle fermé ignoré, charge limitée à 80 % (batterie
  toujours branchée), Docker, Tailscale SSH sur l'hôte ; aucun port ouvert
  sur la box. Avant : application Google **en production**.

## Abandonné

- Suivi de l'entraînement sportif (migration 003).
- systemd et `sudo tailscale serve` sur l'hôte : remplacés par Docker.
- Hébergement gratuit dans le cloud : Oracle Always Free (une instance
  « inactive » 7 jours peut être reprise, et l'assistant est presque
  toujours inactif) et Google Cloud `e2-micro` (carte bancaire demandée,
  données aux États-Unis).
- Rayons choisis dans la page, règle du singulier pour fusionner les noms :
  remplacés par le catalogue écrit à la main.
- Sauvegardes dans le dossier du projet, même ignorées par git : risque de
  commit, et effacées par `git clean`.
- Découper en microservices (agent, base, front) : pas de vraie frontière
  à cette échelle ; conteneurs séparés seulement pour Tailscale (autre
  logiciel) et la sauvegarde (sans réseau).

## À faire

- **Évaluation chiffrée** (le cœur du portfolio) : environ 50 faux mails
  dans `evals/` (réunion, facture, spam, urgent, newsletter, **tentatives
  d'injection**) ; mesurer le tri, l'extraction des dates et tâches, et la
  part des injections ignorées ; comparer Haiku et Sonnet ; résultats
  dans le README.
- Page « Réglages » : foyer, langue et devise dans la base, `.env` pour
  les secrets seulement.
- Questions de confirmation traduites selon `ASSISTANT_LANGUAGE`.
- Sauvegardes chiffrées (`age`, clé publique sur le serveur) et copie hors
  de la machine.
- Plus tard : brouillons de réponse (`gmail.compose`, jamais `send`), brief
  planifié avec notification.
