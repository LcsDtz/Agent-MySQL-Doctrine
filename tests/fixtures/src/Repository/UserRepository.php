<?php
namespace App\Repository;

use App\Entity\User;
use Doctrine\Bundle\DoctrineBundle\Repository\ServiceEntityRepository;

class UserRepository extends ServiceEntityRepository
{
    /** Page d'utilisateurs avec leurs commandes (page 1-based). */
    public function findPageWithOrders(int $page, int $size = 20): array
    {
        return $this->createQueryBuilder('u')
            ->leftJoin('u.orders', 'o')->addSelect('o')
            ->orderBy('u.id', 'ASC')
            ->setFirstResult(($page - 1) * $size)
            ->setMaxResults($size)                         // LIMIT appliqué aux lignes jointes, pas aux utilisateurs
            ->getQuery()->getResult();
    }
}
