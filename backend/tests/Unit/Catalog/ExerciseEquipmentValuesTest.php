<?php

namespace Tests\Unit\Catalog;

use App\Support\Catalog\ExerciseEquipmentValues;
use Tests\TestCase;

class ExerciseEquipmentValuesTest extends TestCase
{
    public function test_normalizes_case_insensitive_canonical_values(): void
    {
        $this->assertSame('Barra', ExerciseEquipmentValues::normalize('barra'));
        $this->assertSame('Máquina', ExerciseEquipmentValues::normalize('máquina'));
    }

    public function test_preserves_custom_equipment_text(): void
    {
        $this->assertSame('Cabo custom', ExerciseEquipmentValues::normalize('Cabo custom'));
        $this->assertFalse(ExerciseEquipmentValues::isCanonical('Cabo custom'));
    }
}