<?php
namespace App\Entity;

use Doctrine\Common\Collections\ArrayCollection;
use Doctrine\Common\Collections\Collection;
use Doctrine\ORM\Mapping as ORM;

#[ORM\Entity(repositoryClass: \App\Repository\UserRepository::class)]
#[ORM\Table(name: 'app_user')]
#[ORM\Index(columns: ['status'], name: 'idx_user_status')]
class User
{
    #[ORM\Id, ORM\GeneratedValue, ORM\Column]
    private ?int $id = null;

    #[ORM\Column(length: 180, unique: true)]
    private string $email;

    #[ORM\Column(length: 20)]
    private string $status = 'active';

    #[ORM\Column]
    private \DateTimeImmutable $createdAt;

    /** @var Collection<int, Order> */
    #[ORM\OneToMany(mappedBy: 'user', targetEntity: Order::class)]
    private Collection $orders;

    /** OneToOne inverse : sans FK ici, Doctrine le charge toujours en eager (requête supplémentaire par User). */
    #[ORM\OneToOne(mappedBy: 'user', targetEntity: Profile::class)]
    private ?Profile $profile = null;

    public function __construct() { $this->orders = new ArrayCollection(); }
    public function getProfile(): ?Profile { return $this->profile; }
    public function getId(): ?int { return $this->id; }
    public function getEmail(): string { return $this->email; }
    public function getOrders(): Collection { return $this->orders; }
}
