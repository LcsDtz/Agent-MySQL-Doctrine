<?php
namespace App\Entity;

use Doctrine\ORM\Mapping as ORM;

#[ORM\Entity]
#[ORM\Table(name: 'customer_order')]
class Order
{
    #[ORM\Id, ORM\GeneratedValue, ORM\Column]
    private ?int $id = null;

    #[ORM\ManyToOne(targetEntity: User::class, inversedBy: 'orders')]
    #[ORM\JoinColumn(nullable: false)]
    private User $user;

    #[ORM\Column(type: 'decimal', precision: 10, scale: 2)]
    private string $total;

    #[ORM\Column(length: 20)]
    private string $status;

    #[ORM\Column]
    private \DateTimeImmutable $createdAt;

    /** @var \Doctrine\Common\Collections\Collection<int, Tag> */
    #[ORM\ManyToMany(targetEntity: Tag::class, inversedBy: 'orders')]
    #[ORM\JoinTable(name: 'order_tag')]
    private \Doctrine\Common\Collections\Collection $tags;

    public function getTags(): \Doctrine\Common\Collections\Collection { return $this->tags; }
    public function getId(): ?int { return $this->id; }
    public function getUser(): User { return $this->user; }
    public function getTotal(): string { return $this->total; }
}
