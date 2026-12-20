<?php
namespace App\Entity;

use Doctrine\ORM\Mapping as ORM;

/** Côté propriétaire du OneToOne (FK profile.user_id). */
#[ORM\Entity]
class Profile
{
    #[ORM\Id, ORM\GeneratedValue, ORM\Column]
    private ?int $id = null;

    #[ORM\OneToOne(inversedBy: 'profile', targetEntity: User::class)]
    #[ORM\JoinColumn(nullable: false, unique: true)]
    private User $user;

    #[ORM\Column(length: 100, nullable: true)]
    private ?string $city = null;
}
