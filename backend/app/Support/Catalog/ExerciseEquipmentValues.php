<?php

namespace App\Support\Catalog;

/**
 * Valores canônicos do campo {@see ExerciseCatalog::$equipment} (string livre no banco).
 *
 * Evolução futura (fora do escopo atual): tabela `exercise_equipments` + FK opcional;
 * até lá, manter esta lista para seed, validação e filtros consistentes.
 */
final class ExerciseEquipmentValues
{
    /** @var list<string> */
    public const CANONICAL = [
        'Barra',
        'Halteres',
        'Máquina',
        'Polia',
        'Peso corporal',
        'Elástico',
        'Kettlebell',
        'Smith',
        'TRX',
        'Outro',
    ];

    public static function isCanonical(?string $value): bool
    {
        if ($value === null || $value === '') {
            return true;
        }

        return in_array($value, self::CANONICAL, true);
    }

    public static function normalize(?string $value): ?string
    {
        if ($value === null || trim($value) === '') {
            return null;
        }

        $trimmed = trim($value);
        foreach (self::CANONICAL as $canonical) {
            if (strcasecmp($canonical, $trimmed) === 0) {
                return $canonical;
            }
        }

        return $trimmed;
    }
}