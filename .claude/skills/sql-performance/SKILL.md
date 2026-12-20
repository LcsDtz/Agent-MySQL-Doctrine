---
name: sql-performance
description: Performance MySQL/Doctrine — EXPLAIN/EXPLAIN ANALYZE, index simples et composites, jointures, pagination performante, détection et correction des N+1 (lazy/eager, fetch join, DTO).
---

# Performance SQL et Doctrine

Ne jamais inventer un résultat EXPLAIN ni un gain chiffré : parler d'estimation, ou demander à l'utilisateur de coller l'EXPLAIN. Consulter uniquement les index/entités des tables concernées.

## Analyse d'une requête (checklist, s'arrêter au premier vrai problème)
1. `WHERE` non sargable : fonction sur colonne indexée (`DATE(col)`, `LOWER(col)`), `LIKE '%x'`, conversion de type implicite (varchar comparé à un entier), `OR` sur colonnes différentes (-> `UNION` ou index séparés).
2. Index manquant/mal ordonné : composite = égalités d'abord, puis plage, puis `ORDER BY`. Règle du préfixe gauche. Un index sur colonne à faible cardinalité (bool, status) seul est rarement utile.
3. `ORDER BY`/`GROUP BY` : `Using filesort`/`Using temporary` -> index couvrant l'ordre; `ORDER BY` + `LIMIT` sur un index évite le tri complet.
4. Jointures : clés étrangères indexées des deux côtés, types identiques, jointures inutiles (supprimer si aucune colonne utilisée et cardinalité 1:1), `LEFT JOIN` qui devrait être `INNER`.
5. Sous-requêtes : corrélées exécutées par ligne -> `JOIN`/`EXISTS`/CTE; `IN (SELECT ...)` correct en MySQL 8 (semi-join) mais préférer `EXISTS` si doute.
6. `SELECT *` / colonnes inutiles; index couvrant possible si peu de colonnes.
7. `COUNT(*)` sur énormes tables à chaque page; `SELECT COUNT(DISTINCT ...)` coûteux.
8. Requêtes répétées -> regrouper (`WHERE id IN (...)`), cacher.

## EXPLAIN
- `EXPLAIN SELECT ...` (plan estimé, sûr). `EXPLAIN ANALYZE` (MySQL 8.0.18+) **exécute** la requête : SELECT sûr uniquement.
- À lire : `type` (`ALL` = full scan; viser `ref`/`range`/`eq_ref`/`const`), `key` (index choisi, NULL = aucun), `rows` (estimé), `filtered`, `Extra` (`Using filesort`, `Using temporary`, `Using index` = couvrant, `Using where`).
- Ajouter un index = DDL : le proposer (`CREATE INDEX ...`), ne pas l'exécuter. Côté Doctrine : `#[ORM\Index(columns: [...], name: ...)]` + migration générée par l'utilisateur.

## Pagination performante
`OFFSET` grand = lire et jeter N lignes. Alternatives : keyset (`WHERE (created_at, id) < (:d, :id) ORDER BY created_at DESC, id DESC LIMIT n`, index sur `(created_at, id)`), ou "deferred join" (sous-requête qui ne sélectionne que les ids puis jointure). Éviter `COUNT(*)` coûteux (compte approximatif, "page suivante" sans total).

## N+1 (Doctrine)
Cause : une requête pour la liste + une requête par élément pour une association non chargée (proxy lazy, collection `OneToMany`/`ManyToMany`, `ManyToOne` accédé en boucle), dans contrôleurs, services, templates Twig (`{% for o in user.orders %}`), sérialiseurs (Serializer/normalizers qui parcourent les relations), ou appels de repository dans une boucle (`findBy` par id).

Détection : lire le fichier visé, repérer boucle + accès à association/repository, citer `fichier:lignes`, vérifier le mapping (`fetch`, `OneToOne` inverse = toujours eager = N+1 caché).

Corrections, du plus ciblé au plus lourd :
- **Projection/DTO** (`NEW Dto(...)`, `select('u.id, o.total')`) : si on n'a besoin que de quelques champs (souvent le meilleur choix en lecture).
- **`addSelect('o')` + `leftJoin`** (fetch join) pour associations **ManyToOne/OneToOne** : sûr. Pour **collections** (`OneToMany`/`ManyToMany`) : duplication de lignes SQL, `setMaxResults` faux sans `Paginator`, volume hydraté multiplié, un seul fetch join de collection par requête conseillé.
- **Requête groupée** : charger les parents (page), puis `findBy(['parent' => $ids])` en une requête et indexer en PHP — évite le fetch join de collection avec pagination.
- **`fetch: 'EXTRA_LAZY'`** pour `count()`/`contains()` de collections sans les charger. `fetch: 'EAGER'` global : à éviter (charge toujours, masque le problème).
- **Agrégat SQL** (`COUNT`, `SUM` en `GROUP BY`) plutôt que `$user->getOrders()->count()` en boucle.
- Résultat attendu à annoncer : nombre de requêtes avant/après (ex. 1+N -> 1 ou 2), sans prétendre à une mesure non faite. Outil de vérification côté dev : Symfony Profiler (onglet Doctrine) / `doctrine:query:sql`.
