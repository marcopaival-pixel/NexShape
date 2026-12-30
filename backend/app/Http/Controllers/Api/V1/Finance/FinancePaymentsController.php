<?php

namespace App\Http\Controllers\Api\V1\Finance;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Services\FinanceHub\FinanceHubEligibilityService;
use App\Services\FinanceHub\FinancePaymentExporter;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class FinancePaymentsController extends Controller
{
    public function index(Request $request, FinancePaymentExporter $exporter): JsonResponse
    {
        $validated = $request->validate([
            'cursor' => ['nullable', 'string', 'max:512'],
            'updated_since' => ['nullable', 'date'],
            'updated_until' => ['nullable', 'date', 'after:updated_since'],
            'limit' => ['nullable', 'integer', 'min:1', 'max:100'],
        ]);

        $limit = (int) ($validated['limit'] ?? 100);
        [$cursorAt, $cursorId] = $exporter->decodeCursor($validated['cursor'] ?? null);

        $query = app(FinanceHubEligibilityService::class)
            ->scopeEligiblePayments(
                Payment::query()->with(['user:id,academy_company_id'])
            )
            ->orderBy('updated_at')
            ->orderBy('id');

        if (! empty($validated['updated_since'])) {
            $query->where('updated_at', '>=', $validated['updated_since']);
        }
        if (! empty($validated['updated_until'])) {
            $query->where('updated_at', '<', $validated['updated_until']);
        }

        if ($cursorAt !== null && $cursorId !== null) {
            $query->where(function ($q) use ($cursorAt, $cursorId) {
                $q->where('updated_at', '>', $cursorAt)
                    ->orWhere(function ($q2) use ($cursorAt, $cursorId) {
                        $q2->where('updated_at', '=', $cursorAt)->where('id', '>', $cursorId);
                    });
            });
        }

        $rows = $query->limit($limit + 1)->get();
        $hasMore = $rows->count() > $limit;
        if ($hasMore) {
            $rows = $rows->take($limit);
        }

        $data = $rows->map(fn (Payment $p) => $exporter->toCanonicalRecord($p))->values();

        $last = $rows->last();

        return response()->json([
            'schema_version' => '1.0',
            'data' => $data,
            'pagination' => [
                'next_cursor' => $hasMore && $last ? $exporter->encodeCursor($last) : null,
                'has_more' => $hasMore,
                'as_of' => now()->toIso8601String(),
            ],
        ]);
    }
}