<?php
namespace App\Repository;

use App\Entity\Order;
use Doctrine\Bundle\DoctrineBundle\Repository\ServiceEntityRepository;

class OrderRepository extends ServiceEntityRepository
{
    /** Retourne les labels de tags par commande de l'utilisateur. */
    public function tagLabelsByOrder(int $userId): array
    {
        $result = [];
        foreach ($this->findBy(['user' => $userId]) as $order) {
            foreach ($order->getTags() as $tag) {          // lazy ManyToMany : 1 requête par commande
                $result[$order->getId()][] = $tag->getLabel();
            }
        }
        return $result;
    }

    /** Dernières commandes payées d'un utilisateur (filtre user_id + status, tri created_at). */
    public function latestPaidByUser(int $userId): array
    {
        return $this->createQueryBuilder('o')
            ->andWhere('o.user = :user')->andWhere('o.status = :status')
            ->setParameter('user', $userId)->setParameter('status', 'paid')
            ->orderBy('o.createdAt', 'DESC')
            ->setMaxResults(20)
            ->getQuery()->getResult();
    }
}
