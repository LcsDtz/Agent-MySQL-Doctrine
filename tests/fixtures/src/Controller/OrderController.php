<?php
namespace App\Controller;

use App\Repository\OrderRepository;
use Symfony\Bundle\FrameworkBundle\Controller\AbstractController;
use Symfony\Component\HttpFoundation\Response;

class OrderController extends AbstractController
{
    public function list(OrderRepository $orders): Response
    {
        // renders templates/order/list.html.twig
        return $this->render('order/list.html.twig', ['orders' => $orders->findBy([], ['id' => 'DESC'], 50)]);
    }
}
