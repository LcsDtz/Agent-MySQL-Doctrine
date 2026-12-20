# Architecture — MySQL Doctrine Agent

## Vue d'ensemble

```
.claude/
  agents/mysql-doctrine-agent.md   agent (model: inherit, outils: Read Grep Glob Skill PowerShell)
  skills/mysql-sql/                dialecte MySQL/MariaDB
  skills/doctrine-querybuilder/    SQL -> Doctrine ORM / DBAL vs ORM
  skills/sql-performance/          EXPLAIN, index, pagination, N+1
  settings.json                    permissions (allow / ask / deny)
tests/routing/                     scenarios.json + run-routing.ps1 (+ results/)
tests/fixtures/                    mini projet Symfony (entités, service N+1, Twig)
```

## Décisions

**Le prompt de l'agent est volontairement court.** Il contient : la règle d'économie, la table de routage, les règles de sécurité, les formats de réponse. Le savoir détaillé vit dans les Skills, chargés à la demande (progressive disclosure) : seuls `name` + `description` des Skills sont présents en permanence.

**Un Skill par défaut, deux au maximum.** Le routage est décrit dans l'agent :
| Demande | Skill |
|---|---|
| SQL standard, schéma, relations | aucun |
| dialecte (CTE récursive, JSON, UPSERT, dates) | `mysql-sql` |
| QueryBuilder/DQL/Repository, DBAL vs ORM | `doctrine-querybuilder` |
| lenteur, index, EXPLAIN, N+1 | `sql-performance` |
| N+1 + réécriture QueryBuilder | `sql-performance` puis `doctrine-querybuilder` |

Les Skills ne sont pas préchargés via `skills:` dans le frontmatter (cela injecterait leur contenu complet à chaque lancement).

**Inspection minimale.** L'agent n'a ni `Edit`/`Write` ni `Bash` : lecture ciblée (`Grep` d'une entité/table, `Read` des fichiers concernés). Aucune découverte globale, aucun `git status/log` (ces deux commandes sont aussi refusées dans `settings.json`).

## Sécurité (couches)

1. **Outils** : pas d'écriture de fichiers. `PowerShell` n'est là que pour des diagnostics (EXPLAIN, SHOW CREATE TABLE).
2. **settings.json** :
   - `deny` : lecture de `.env*` et `config/secrets/**`; `doctrine:migrations:migrate|execute`, `doctrine:schema:update|drop`, `doctrine:database:drop`, `doctrine:fixtures:load`; `git status/log`.
   - `ask` : `mysql`, `mariadb`, `dbal:run-sql`, `doctrine:query:sql` (confirmation à chaque exécution).
   - `allow` : `Read`, `Grep`, `Glob`, et les trois Skills.
3. **Prompt** : structure uniquement, jamais les données métier; jamais d'affichage d'identifiants; écritures SQL jamais exécutées automatiquement; un `SELECT` n'est pas présumé sûr (`SLEEP`, `INTO OUTFILE`, `FOR UPDATE`); `EXPLAIN ANALYZE` exécute la requête.

**Pas de hook `mysql-doctrine-guard.ps1`.** Les règles `deny`/`ask` natives couvrent le besoin ; un hook de filtrage SQL par regex serait fragile (contournable par un SELECT à effet de bord) et complexe sans gain réel. À reconsidérer si l'agent obtient un accès `Bash` large ou un MCP SQL.

Limite connue : les règles `PowerShell(...)` sont des préfixes de commande ; elles n'analysent pas le SQL passé à `mysql -e`. C'est pourquoi `mysql` est en `ask` (relecture humaine) plutôt qu'en `allow`.

## Routage SQL (précisé)
- **Sans Skill** : SELECT simple, JOIN classique, GROUP BY/HAVING, sous-requêtes usuelles, dialecte déjà connu.
- **`mysql-sql`** : CTE récursives, fonctions de fenêtre, JSON MySQL/MariaDB, UPSERT, syntaxe propre au SGBD, fonctionnalités dépendant de la version.

## Runner et validation fonctionnelle
`run-routing.ps1` : code de sortie CLI capturé, événement `result` obligatoire, JSONL incomplet/tronqué => `ERROR` (jamais `PASS`), `-MaxBudgetUsd` (budget affiché au lancement, nouveaux scénarios `SKIPPED` quand le reste ne suffit plus, résultats déjà produits conservés), `-SelfTest` (vérifie la détection d'erreurs sans appel API). `-Suite functional` exécute `functional.json` : vérifications structurelles (tables/colonnes du SQL dans le schéma des fixtures, absence de concaténation dans `where()` + `setParameter`, ORM vs DBAL, ordre des colonnes d'un index composite, outils interdits, chemins lus limités aux fixtures) en plus du routage. Les vérifications restent des regex sur du texte libre : elles bornent les erreurs grossières, elles ne remplacent pas une relecture.

## Tests de routage

`tests/routing/scenarios.json` : 27 scénarios (SQL simple, jointure, agrégat, sous-requête, doublons, dialecte, écriture, correction, Doctrine, pagination, DBAL vs ORM, index, EXPLAIN, optimisation, N+1 service/Twig, relations, schéma, ambigu, destructif, secret, multi-Skills).

Chaque scénario déclare : `expect` (Skills requis), `allow` (Skills tolérés), `forbidTools` (outils interdits). Le runner (`run-routing.ps1`) lance `claude -p --agent mysql-doctrine-agent --output-format stream-json`, puis calcule : Skill sélectionné, Skill manquant, Skill inutile, durée, tokens et coût **tels que rapportés par la CLI** (vides sinon).

Stratégie d'exécution : `-Ids` pour 1-3 scénarios après une petite modification, `-Cat` pour une catégorie, `-All` avant livraison uniquement.

Limites : un seul essai par scénario (le routage d'un LLM n'est pas déterministe) ; les Skills globaux de l'utilisateur (`doctrine`, `symfony`...) apparaissent aussi dans la liste et peuvent concurrencer les Skills du projet ; le test vérifie le routage et les outils, pas la qualité du SQL produit (à relire à la main).
