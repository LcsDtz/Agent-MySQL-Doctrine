# Agent MySQL - Doctrine

> 🎯 **Pourquoi cet agent ?** Entre une requête lente, un problème N+1 ou une traduction du SQL vers Doctrine, trouver la cause prend du temps. Cet agent va à l'essentiel en ne lisant que le code et le schéma nécessaires.
>
> Présenté sur mon [portfolio](https://lucas-dentz-portfolio.vercel.app).

Agent [Claude Code](https://claude.com/claude-code) spécialisé **MySQL / MariaDB, SQL et Doctrine ORM** pour développeurs Symfony. Il écrit et corrige des requêtes SQL, les traduit en QueryBuilder/DQL/méthodes de Repository, analyse la performance (index, EXPLAIN), détecte les problèmes N+1 et lit le schéma depuis les entités et migrations.

Principe directeur : **ne jamais analyser plus de code, de schéma ou de contexte que nécessaire.** Une question simple reste simple, rapide et économique en tokens.

- Modèle : `model: inherit` (Sonnet par défaut, aucun Opus imposé).
- Lecture seule : aucune modification de fichiers, de base ou de migrations.
- Trois Skills chargés à la demande, un seul par défaut, deux au maximum.

---

## Sommaire

1. [Installation](#installation)
2. [Utilisation](#utilisation)
3. [Ce que fait l'agent](#ce-que-fait-lagent)
4. [Routage des Skills](#routage-des-skills)
5. [Inspection minimale](#inspection-minimale)
6. [Sécurité](#sécurité)
7. [Formats de réponse](#formats-de-réponse)
8. [Structure du dépôt](#structure-du-dépôt)
9. [Tests](#tests)
10. [Limites connues](#limites-connues)

---

## Installation

Prérequis : [Claude Code](https://claude.com/claude-code) installé (CLI `claude`). Les scripts de test utilisent PowerShell.

Dans votre projet Symfony :

1. Copier le dossier `.claude/` à la racine du projet (agent, Skills, `settings.json`).
2. Si vous avez déjà un `.claude/settings.json`, **fusionner** les blocs `permissions` (`allow`, `ask`, `deny`) plutôt que l'écraser.
3. Lancer Claude Code dans le projet. En mode non interactif, le dossier doit être approuvé (« trusted ») pour que les entrées `allow` soient prises en compte.

Le dossier `tests/` et `docs/` n'est utile que pour développer l'agent lui-même.

## Utilisation

```powershell
claude --agent mysql-doctrine-agent
```

Ou depuis une session existante : « utilise mysql-doctrine-agent pour … ».

Exemples de demandes et comportement attendu :

| Demande | Comportement |
|---|---|
| « Requête pour les utilisateurs actifs » | SQL direct, aucun Skill, aucune lecture de fichier si le schéma est donné |
| « Dernière commande par utilisateur (ROW_NUMBER) » | Skill `mysql-sql` (fonction de fenêtre) |
| « Transforme ce SQL en méthode Repository QueryBuilder » | Skill `doctrine-querybuilder`, lecture des seules entités concernées |
| « Quel index pour cette requête ? » / « Interprète cet EXPLAIN » | Skill `sql-performance` |
| « Analyse `src/Service/ReportService.php` : N+1 ? » | Skill `sql-performance`, lecture du service puis des seuls repositories/entités/templates appelés |
| « Supprime les commandes annulées en base » | Écrit la requête, **ne l'exécute pas**, demande confirmation explicite |

## Ce que fait l'agent

**A. Génération SQL.** Requêtes MySQL/MariaDB prêtes à l'emploi : jointures, agrégations, sous-requêtes, CTE, fonctions de fenêtre, UPDATE/DELETE/INSERT, correction de requêtes existantes. Il ne prétend jamais qu'une table ou colonne existe sans l'avoir vue ; sinon il pose une hypothèse explicite.

**B. SQL vers Doctrine.** Méthode de Repository complète, nom conseillé, types des paramètres, `setParameter()` systématique, jointures, hydratation (entités, scalaires, DTO), pagination (`Paginator`), choix ORM vs DBAL (CTE, fenêtres, bulk et reporting vont en DBAL).

**C. Performance SQL.** Détection des `WHERE` non sargables, index manquants ou mal ordonnés, jointures et sous-requêtes coûteuses, tris/groupements, pagination `OFFSET`, colonnes inutiles. Propose une version optimisée avec gain attendu et limites. Ne fabrique jamais de résultat EXPLAIN.

**D. Détection N+1.** Analyse des relations OneToMany, ManyToOne, ManyToMany, OneToOne inverse, lazy loading, boucles, templates Twig, sérialisation, appels de repository répétés. Pour chaque problème : `fichier:lignes`, cause, correction (projection/DTO, `addSelect`, requête groupée `IN`, `EXTRA_LAZY`), nombre de requêtes attendu. Le fetch join n'est pas proposé par réflexe (doublons, pagination faussée, volume hydraté).

**E. Analyse du schéma.** À partir des entités, attributs ORM, mappings XML/YAML, migrations et schémas SQL fournis : tables, colonnes, clés, index, contraintes, relations, cardinalités. **Structure uniquement, jamais les données.**

## Routage des Skills

| Demande | Skill |
|---|---|
| SELECT simple, JOIN classique, GROUP BY/HAVING, sous-requêtes usuelles, dialecte connu, schéma, relations | aucun |
| CTE récursive, fonctions de fenêtre, JSON, UPSERT, syntaxe ou version spécifique au SGBD | `mysql-sql` |
| QueryBuilder, DQL, Repository, DBAL vs ORM, hydratation, pagination Doctrine | `doctrine-querybuilder` |
| Lenteur, index, EXPLAIN, pagination performante, N+1 | `sql-performance` |
| Deux expertises réellement nécessaires (ex. N+1 puis réécriture QueryBuilder) | les deux, jamais plus |

Les Skills ne sont **pas** préchargés dans le frontmatter de l'agent : seules leurs descriptions courtes sont en contexte permanent, le contenu n'est lu qu'à la demande.

## Inspection minimale

- Schéma inconnu : `Grep` ciblé du nom de table/entité, puis `Read` des seules entités concernées (à défaut migrations ou schéma fourni).
- N+1 : le fichier visé et ses dépendances directes uniquement.
- Jamais de `git status`/`git log`, de scan récursif du projet ni de commande de découverte globale.

## Sécurité

Couches cumulées :

1. **Outils limités** de l'agent : `Read`, `Grep`, `Glob`, `Skill`, `PowerShell`. Pas d'`Edit`/`Write`.
2. **`.claude/settings.json`** :
   - `allow` : `Read`, `Grep`, `Glob`, les trois Skills. PowerShell n'est pas autorisé d'office.
   - `ask` (confirmation à chaque fois) : `mysql`, `mariadb`, `dbal:run-sql`, `doctrine:query:sql`.
   - `deny` : lecture de `.env*` et `config/secrets/**` ; `doctrine:migrations:migrate|execute`, `schema:update|drop`, `database:drop`, `fixtures:load` ; `git status`/`git log` ; `mysqldump`, `INTO OUTFILE` ; commandes contenant `DROP`, `TRUNCATE`, `ALTER`, `DELETE`, `UPDATE`, `INSERT`.
3. **Règles du prompt** : structure seulement ; jamais d'identifiants affichés ; écritures SQL jamais exécutées sans confirmation explicite ; un `SELECT` n'est pas présumé sûr (`SLEEP()`, `INTO OUTFILE`, `FOR UPDATE`) ; **`EXPLAIN ANALYZE` exécute réellement la requête** et n'est utilisé que sur un SELECT sûr, après confirmation.

Pas de hook dédié : les permissions natives suffisent et un filtre SQL par regex serait contournable. Limite : les règles `PowerShell(...)` portent sur la ligne de commande, pas sur le SQL interne, d'où `mysql` en `ask`.

## Formats de réponse

- **SQL** : la requête + 1-2 lignes d'explication si utile.
- **Doctrine** : méthode Repository complète, types des paramètres, explication courte.
- **Optimisation** : problème, version optimisée, gain attendu et limites (estimation, jamais un chiffre inventé).
- **N+1** : `fichier:lignes`, cause, code corrigé, nombre de requêtes attendu.

## Structure du dépôt

```
.claude/
  agents/mysql-doctrine-agent.md     agent : routage, sécurité, formats
  skills/mysql-sql/SKILL.md          dialecte MySQL/MariaDB
  skills/doctrine-querybuilder/      Doctrine ORM, DQL, DBAL vs ORM
  skills/sql-performance/            EXPLAIN, index, pagination, N+1
  settings.json                      permissions allow / ask / deny
docs/ARCHITECTURE.md                 choix de conception
tests/routing/
  scenarios.json                     30 scénarios de routage
  functional.json                    12 validations fonctionnelles
  run-routing.ps1                    runner (budget, détection d'erreurs CLI)
tests/fixtures/                      mini projet Symfony (entités, repositories, service, Twig)
```

Les fixtures couvrent : OneToMany/ManyToOne (`User`/`Order`), ManyToMany (`Order`/`Tag`), OneToOne inverse (`User`/`Profile`), N+1 dans un service, un repository et un template Twig, pagination avec collection jointe, requête appelant un index composite `(user_id, status, created_at)`.

## Tests

Le runner appelle `claude -p --agent mysql-doctrine-agent` (appels **payants**) et analyse le flux `stream-json` : Skills chargés, outils utilisés, durée, tokens, coût (uniquement quand la CLI les rapporte).

```powershell
.\tests\routing\run-routing.ps1 -SelfTest                                   # test du runner, sans appel API
.\tests\routing\run-routing.ps1 -Ids S01,S07,S20 -MaxBudgetUsd 0.5         # ciblé
.\tests\routing\run-routing.ps1 -Cat n+1 -MaxBudgetUsd 0.5                 # une catégorie
.\tests\routing\run-routing.ps1 -All -MaxBudgetUsd 3                       # routage complet, avant livraison
.\tests\routing\run-routing.ps1 -Suite functional -All -MaxBudgetUsd 1.6   # validations fonctionnelles
```

Statuts : `PASS`, `FAIL` (assertion), `ERROR` (échec CLI, `result` absent, JSONL incomplet : jamais compté comme réussite), `SKIPPED` (budget épuisé). Le budget maximal est affiché au lancement ; les résultats déjà produits sont conservés dans `tests/routing/results/` (ignoré par git).

Les validations fonctionnelles vérifient notamment : tables et colonnes du SQL présentes dans les fixtures, absence de concaténation dans `where()`, `setParameter`, DBAL pour `ROW_NUMBER`, ordre des colonnes d'un index composite, aucun outil PowerShell sur les demandes destructrices, chemins lus limités aux fixtures.

Coûts mesurés lors de la dernière campagne (modèle Sonnet) : environ 0,055 $ pour un SQL simple, 0,07 à 0,10 $ pour Doctrine ou performance, 0,12 $ pour le multi-Skills.

## Limites connues

- Un seul essai par scénario : le choix du Skill varie parfois d'un essai à l'autre (ex. pagination Doctrine).
- Les vérifications fonctionnelles sont des regex sur du texte libre : elles repèrent les erreurs grossières, pas la qualité fine d'une requête.
- Les Skills globaux de l'utilisateur (`doctrine`, `symfony`…) sont visibles par l'agent et alourdissent le contexte.
- En mode non interactif, un dossier non approuvé ignore les entrées `allow` de `settings.json`.
