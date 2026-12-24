<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Controllers\FoodLookupController as WebFoodLookupController;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class FoodLookupController extends Controller
{
    public function __construct(
        private WebFoodLookupController $webController,
    ) {}

    public function search(Request $request): JsonResponse
    {
        return $this->webController->search($request);
    }

    public function product(Request $request, string $code): JsonResponse
    {
        return $this->webController->product($request, $code);
    }
}
