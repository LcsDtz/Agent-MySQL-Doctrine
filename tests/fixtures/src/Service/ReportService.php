<?php
namespace App\Service;

use App\Repository\UserRepository;

class ReportService
{
    public function __construct(private UserRepository $users) {}

    public function revenueByUser(): array
    {
        $rows = [];
        foreach ($this->users->findBy(['status' => 'active']) as $user) {
            $sum = 0.0;
            foreach ($user->getOrders() as $order) {
                $sum += (float) $order->getTotal();
            }
            $rows[] = ['email' => $user->getEmail(), 'revenue' => $sum, 'count' => count($user->getOrders())];
        }
        return $rows;
    }
}
