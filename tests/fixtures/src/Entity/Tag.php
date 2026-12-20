<?php
namespace App\Entity;

use Doctrine\Common\Collections\ArrayCollection;
use Doctrine\Common\Collections\Collection;
use Doctrine\ORM\Mapping as ORM;

/** ManyToMany Order <-> Tag, table de jointure order_tag, côté propriétaire = Order. */
#[ORM\Entity]
class Tag
{
    #[ORM\Id, ORM\GeneratedValue, ORM\Column]
    private ?int $id = null;

    #[ORM\Column(length: 50, unique: true)]
    private string $label;

    /** @var Collection<int, Order> */
    #[ORM\ManyToMany(targetEntity: Order::class, mappedBy: 'tags')]
    private Collection $orders;

    public function __construct() { $this->orders = new ArrayCollection(); }
    public function getLabel(): string { return $this->label; }
}
