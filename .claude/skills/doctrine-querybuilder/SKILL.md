---
name: doctrine-querybuilder
description: Traduire du SQL en Doctrine ORM (QueryBuilder, DQL, méthode de Repository Symfony), paramètres typés, jointures, hydratation, pagination, choix ORM vs DBAL.
---

# Doctrine ORM : QueryBuilder / DQL / Repository

Lire uniquement les entités et relations nécessaires (propriétés mappées, `targetEntity`, `mappedBy`/`inversedBy`). Vérifier la version de Doctrine si une API diffère (ORM 2 vs 3).

## Gabarit de méthode Repository
```php
/** @return list<User> */
public function findActiveWithMinOrders(int $min, \DateTimeImmutable $since): array
{
    return $this->createQueryBuilder('u')
        ->innerJoin('u.orders', 'o')
        ->andWhere('u.status = :status')
        ->andWhere('o.createdAt >= :since')
        ->setParameter('status', UserStatus::Active)
        ->setParameter('since', $since, Types::DATETIME_IMMUTABLE)
        ->groupBy('u.id')
        ->having('COUNT(o.id) >= :min')
        ->setParameter('min', $min)
        ->orderBy('u.id', 'ASC')
        ->getQuery()
        ->getResult();
}
```
Toujours fournir : méthode complète, nom conseillé (`findXxxBy...`), types des paramètres, explication courte.

## Règles
- Toujours `setParameter()` (jamais de concaténation). Type explicite pour dates (`Types::DATETIME_IMMUTABLE`) et tableaux (`ArrayParameterType::INTEGER`/`Connection::PARAM_INT_ARRAY` selon version) avec `IN (:ids)`.
- DQL/QueryBuilder raisonnent en **entités et propriétés**, pas en tables/colonnes. Pas de `LIMIT` dans DQL : `setMaxResults()`/`setFirstResult()`. Pas d'`UNION`, de CTE, de fonctions de fenêtre, ni de sous-requête dans le `FROM`.
- Jointures : `join/innerJoin/leftJoin('u.orders','o')` ; condition supplémentaire : 4e arg `Join::WITH`. Filtrer une jointure `left` dans `ON`/`WITH`, pas dans `WHERE`.
- Sous-requête : `$qb->expr()->exists($subQb->getDQL())` ou `IN (SELECT ...)` DQL. Existence : `EXISTS`, préférable à un join+groupBy.
- Expressions conditionnelles : `$qb->expr()->andX()/orX()`, `like`, `isNull`, `in`; filtres optionnels : ajouter `andWhere` seulement si le paramètre est non nul.
- **Hydratation** : `getResult()` entités; `getArrayResult()` tableaux (lecture seule, plus léger); `getScalarResult()`/`getSingleScalarResult()` (COUNT/SUM); `getOneOrNullResult()`; `toIterable()` pour gros volumes. `select('u.id, u.email')` => scalaires; `select('NEW App\Dto\UserRow(u.id, u.email)')` => DTO (préféré pour les listes/lectures).
- **Agrégats avec entité** : `select('u', 'COUNT(o.id) AS HIDDEN orderCount')` + `orderBy('orderCount','DESC')` garde l'entité seule dans le résultat.
- **Pagination** : `Doctrine\ORM\Tools\Pagination\Paginator` dès qu'il y a une collection jointe en fetch (évite le LIMIT faussé) ; `new Paginator($query, fetchJoinCollection: true)`. Sans fetch join de collection : `setFirstResult/setMaxResults` suffisent. Gros volumes : pagination keyset (`WHERE id < :last ... LIMIT`).
- **ORM vs DBAL** : ORM/QueryBuilder pour récupérer ou filtrer des entités et utiliser les relations. DBAL (`$connection->executeQuery($sql, $params, $types)`, `fetchAllAssociative()`) pour CTE, fenêtres, UNION, reporting, bulk UPDATE/DELETE massifs, requêtes spécifiques MySQL. ORM `NativeQuery` + `ResultSetMapping` seulement si l'on veut des entités depuis du SQL natif. DQL `UPDATE`/`DELETE` bulk contournent l'UnitOfWork (événements, cascades) : le signaler.
- Conception : requêtes dans les repositories, une méthode = une intention, pas de logique de requête dans contrôleurs/Twig; ne pas retourner un `QueryBuilder` mutable partagé (préférer `Query`/résultat), sauf pour composer des filtres.
- Modifier fichiers uniquement sur demande explicite; sinon fournir le code dans la réponse.
