package br.com.nexshape.academia.ui.nutrition

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import br.com.nexshape.academia.data.api.HydrationReportEntryDto
import br.com.nexshape.academia.data.api.HydrationStatusData
import br.com.nexshape.academia.data.repository.NutritionRepository
import br.com.nexshape.academia.ui.components.NexCard
import br.com.nexshape.academia.ui.components.NexErrorState
import br.com.nexshape.academia.ui.components.NexMuted
import br.com.nexshape.academia.ui.components.NexNeon
import br.com.nexshape.academia.ui.components.NexPrimaryButton
import br.com.nexshape.academia.ui.components.NexShapeScreen
import br.com.nexshape.academia.ui.components.friendlyError
import kotlinx.coroutines.launch

private val climateOptions = listOf(
    "cold" to "Frio",
    "moderate" to "Moderado",
    "hot" to "Quente",
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HydrationScreen(modifier: Modifier = Modifier) {
    val repository = remember { NutritionRepository() }
    val scope = rememberCoroutineScope()
    var hydration by remember { mutableStateOf<HydrationStatusData?>(null) }
    var reports by remember { mutableStateOf<List<HydrationReportEntryDto>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var savingSettings by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var targetInput by remember { mutableStateOf("") }
    var autoTarget by remember { mutableStateOf(true) }
    var climate by remember { mutableStateOf("moderate") }
    var reportDays by remember { mutableStateOf(7) }

    fun reload() {
        scope.launch {
            loading = true
            repository.hydrationStatus()
                .onSuccess {
                    hydration = it
                    targetInput = it.targetMl.toString()
                    autoTarget = it.isAuto
                    error = null
                }
                .onFailure { error = friendlyError(it) }
            repository.hydrationReports(reportDays)
                .onSuccess { reports = it.entries }
            loading = false
        }
    }

    LaunchedEffect(Unit) { reload() }
    LaunchedEffect(reportDays) {
        repository.hydrationReports(reportDays)
            .onSuccess { reports = it.entries }
    }

    NexShapeScreen(
        title = "Hidratação",
        subtitle = "Acompanhe seu consumo diário de água",
        modifier = modifier,
    ) {
        when {
            loading -> {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    CircularProgressIndicator(color = NexNeon)
                }
            }
            error != null && hydration == null -> NexErrorState(error.orEmpty(), onRetry = { reload() })
            else -> LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                item {
                    NexCard {
                        Row(horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Nex Hydra", color = Color.White, fontWeight = FontWeight.Black)
                                val consumed = hydration?.consumedMl ?: 0
                                val target = hydration?.targetMl ?: 0
                                Text("$consumed ml / $target ml", color = NexNeon, modifier = Modifier.padding(top = 4.dp))
                                Text("${hydration?.percentage ?: 0}% da meta", color = NexMuted, modifier = Modifier.padding(top = 2.dp))
                                hydration?.let {
                                    val statusLabel = when (it.status) {
                                        "ahead", "excellent" -> "Adiantado"
                                        "on_track", "good" -> "No alvo"
                                        "behind" -> "Atrasado"
                                        else -> it.status
                                    }
                                    Text(
                                        "Status: $statusLabel (Esperado agora: ${it.expectedNowMl} ml)",
                                        color = NexMuted,
                                        modifier = Modifier.padding(top = 2.dp),
                                    )
                                    Text(
                                        if (it.isAuto) "Meta calculada automaticamente" else "Meta definida manualmente",
                                        color = NexMuted,
                                        modifier = Modifier.padding(top = 2.dp),
                                    )
                                }
                            }
                            Icon(Icons.Default.WaterDrop, contentDescription = null, tint = NexNeon)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 12.dp)) {
                            listOf(250, 350, 500).forEach { amount ->
                                FilterChip(
                                    selected = false,
                                    onClick = {
                                        scope.launch {
                                            repository.addWater(amount)
                                                .onSuccess { reload() }
                                                .onFailure { error = friendlyError(it) }
                                        }
                                    },
                                    label = { Text("+${amount}ml") },
                                )
                            }
                        }
                        hydration?.entries?.forEach { entry ->
                            Row(
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(top = 8.dp),
                            ) {
                                Text("${entry.amountMl} ml adicionado", color = NexMuted)
                                IconButton(onClick = {
                                    scope.launch {
                                        repository.deleteWaterEntry(entry.id)
                                            .onSuccess { reload() }
                                            .onFailure { error = friendlyError(it) }
                                    }
                                }) {
                                    Icon(Icons.Default.Delete, contentDescription = "Excluir agua", tint = Color.White)
                                }
                            }
                        }
                    }
                }

                item {
                    NexCard {
                        Text("Configuracoes", color = Color.White, fontWeight = FontWeight.Black)
                        Row(
                            horizontalArrangement = Arrangement.SpaceBetween,
                            modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Meta automatica", color = Color.White, fontWeight = FontWeight.Bold)
                                Text("Calcula com peso, atividade e clima.", color = NexMuted)
                            }
                            Switch(checked = autoTarget, onCheckedChange = { autoTarget = it })
                        }
                        if (!autoTarget) {
                            OutlinedTextField(
                                value = targetInput,
                                onValueChange = { targetInput = it.filter(Char::isDigit) },
                                label = { Text("Meta diaria (ml)") },
                                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                                singleLine = true,
                            )
                        }
                        Text("Clima", color = NexMuted, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 10.dp))
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 6.dp),
                        ) {
                            climateOptions.forEach { (value, label) ->
                                FilterChip(
                                    selected = climate == value,
                                    onClick = { climate = value },
                                    label = { Text(label) },
                                )
                            }
                        }
                        error?.let {
                            Text(it, color = Color(0xFFFF8A8A), modifier = Modifier.padding(top = 8.dp))
                        }
                        NexPrimaryButton(
                            text = if (savingSettings) "Salvando..." else "Salvar configuracoes",
                            enabled = !savingSettings,
                            onClick = {
                                savingSettings = true
                                scope.launch {
                                    repository.updateHydrationSettings(
                                        waterTargetMl = if (autoTarget) null else targetInput.toIntOrNull(),
                                        isWaterTargetAuto = autoTarget,
                                        climate = climate,
                                    ).onSuccess { reload() }
                                        .onFailure { error = friendlyError(it) }
                                    savingSettings = false
                                }
                            },
                            modifier = Modifier.padding(top = 12.dp),
                        )
                    }
                }

                item {
                    NexCard {
                        Text("Relatorio semanal", color = Color.White, fontWeight = FontWeight.Black)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
                            listOf(7, 14, 30).forEach { days ->
                                FilterChip(
                                    selected = reportDays == days,
                                    onClick = { reportDays = days },
                                    label = { Text("${days}d") },
                                )
                            }
                        }
                        if (reports.isEmpty()) {
                            Text("Sem registros no periodo.", color = NexMuted, modifier = Modifier.padding(top = 8.dp))
                        }
                    }
                }
                items(reports, key = { it.entryDate }) { entry ->
                    NexCard {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(entry.entryDate, color = Color.White, fontWeight = FontWeight.Bold)
                            Text("${entry.totalMl} ml", color = NexNeon)
                        }
                    }
                }
            }
        }
    }
}
