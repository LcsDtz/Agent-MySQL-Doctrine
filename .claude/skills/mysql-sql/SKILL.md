---
name: mysql-sql
description: Syntaxe et dialecte MySQL/MariaDB — CTE, fonctions de fenêtre, dates, JSON, UPSERT, doublons, contraintes. À charger seulement quand une requête SQL demande un détail de dialecte ; pas pour un SELECT/JOIN simple.
---

# MySQL / MariaDB SQL

Vérifier d'abord le SGBD/version si un détail diffère (CTE et fenêtres : MySQL ≥ 8.0, MariaDB ≥ 10.2/10.2.2).

## Règles
- Ne jamais inventer tables/colonnes : utiliser le schéma connu, sinon l'indiquer en commentaire.
- Qualifier les colonnes avec alias dès qu'il y a un JOIN. Lister les colonnes (pas de `SELECT *` en code).
- Paramètres liés (`?`/`:name`) pour toute valeur variable, jamais de concaténation.
- `UPDATE`/`DELETE` : toujours un `WHERE`; proposer d'abord le `SELECT` équivalent et un `LIMIT`/transaction. Ne pas exécuter.

## Mémo
- **JOIN** : `INNER` (intersection), `LEFT` (garder la gauche; filtre sur la droite dans `ON`, pas `WHERE`, sinon il devient INNER). Anti-jointure : `NOT EXISTS` (préféré à `NOT IN` qui casse avec NULL).
- **Agrégats** : `WHERE` filtre les lignes, `HAVING` filtre les groupes. `ONLY_FULL_GROUP_BY` actif par défaut : toute colonne non agrégée doit être dans `GROUP BY` (ou `ANY_VALUE()`).
- **Doublons** : `SELECT email, COUNT(*) c FROM t GROUP BY email HAVING c > 1`. Supprimer en gardant le plus petit id : `DELETE t1 FROM t t1 JOIN t t2 ON t1.email=t2.email AND t1.id>t2.id`.
- **Plusieurs commandes** : `JOIN orders o ON ... GROUP BY u.id HAVING COUNT(o.id) > 1`.
- **N par groupe / dernier par groupe** : `ROW_NUMBER() OVER (PARTITION BY k ORDER BY d DESC)` dans une CTE, filtrer `rn = 1`.
- **CTE** : `WITH c AS (...) SELECT ...`; récursive : `WITH RECURSIVE t AS (base UNION ALL step) SELECT ...` (prévoir une condition d'arrêt; `cte_max_recursion_depth`).
- **UPSERT** : `INSERT ... ON DUPLICATE KEY UPDATE col = VALUES(col)` (MySQL 8.0.20+ préfère l'alias de ligne : `INSERT ... VALUES (...) AS new ON DUPLICATE KEY UPDATE col = new.col`). `INSERT IGNORE` masque les erreurs : à éviter par défaut.
- **UPDATE avec jointure** : `UPDATE a JOIN b ON ... SET a.x = b.y WHERE ...`.
- **Dates** : `NOW()`, `CURDATE()`, `DATE_SUB(NOW(), INTERVAL 30 DAY)`, `DATE_FORMAT(d,'%Y-%m')`, `TIMESTAMPDIFF(DAY,a,b)`. Filtrer une journée sans fonction sur la colonne : `d >= '2026-01-01' AND d < '2026-01-02'` (garde l'index), pas `DATE(d) = ...`.
- **JSON** : `col->>'$.key'`, `JSON_EXTRACT`, `JSON_TABLE` (MySQL 8). Indexer via colonne générée.
- **Texte** : `COALESCE`, `IFNULL`, `CONCAT_WS`, `GROUP_CONCAT(x ORDER BY y SEPARATOR ',')` (tronqué par `group_concat_max_len`).
- **Conditionnel** : `CASE WHEN ... END`, agrégat conditionnel `SUM(status='paid')`.
- **Pagination** : `LIMIT n OFFSET m` simple; grosses tables -> keyset (voir `sql-performance`).
- **Index/contraintes (DDL à proposer, jamais à exécuter)** : `CREATE INDEX idx_t_a_b ON t (a, b)`; `ALTER TABLE t ADD CONSTRAINT fk FOREIGN KEY (c) REFERENCES p(id) ON DELETE ...`; `UNIQUE KEY`. Un DDL sur grosse table verrouille/réécrit : mentionner `ALGORITHM=INPLACE, LOCK=NONE` quand pertinent.
- **Schéma (structure uniquement)** : `SHOW CREATE TABLE t`, `SHOW INDEX FROM t`, `information_schema.COLUMNS/KEY_COLUMN_USAGE`.
