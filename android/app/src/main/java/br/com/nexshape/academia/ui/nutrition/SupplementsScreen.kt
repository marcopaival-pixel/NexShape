package br.com.nexshape.academia.ui.nutrition

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import br.com.nexshape.academia.data.api.SupplementDto
import br.com.nexshape.academia.data.repository.SupplementsRepository
import br.com.nexshape.academia.ui.components.NexCard
import br.com.nexshape.academia.ui.components.NexEmptyState
import br.com.nexshape.academia.ui.components.NexErrorState
import br.com.nexshape.academia.ui.components.NexLoadingState
import br.com.nexshape.academia.ui.components.NexMuted
import br.com.nexshape.academia.ui.components.NexNeon
import br.com.nexshape.academia.ui.components.NexShapeScreen
import br.com.nexshape.academia.ui.components.friendlyError
import kotlinx.coroutines.launch

@Composable
fun SupplementsScreen(modifier: Modifier = Modifier) {
    val repository = remember { SupplementsRepository() }
    val scope = rememberCoroutineScope()
    var supplements by remember { mutableStateOf<List<SupplementDto>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var loggingId by remember { mutableStateOf<Int?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    fun load() {
        loading = true
        error = null
        scope.launch {
            repository.list()
                .onSuccess { supplements = it }
                .onFailure { error = friendlyError(it) }
            loading = false
        }
    }

    LaunchedEffect(Unit) { load() }

    NexShapeScreen(
        title = "Suplementos",
        subtitle = "Smart Stacks e protocolos prescritos.",
        modifier = modifier,
        action = {
            IconButton(onClick = ::load, enabled = !loading) {
                Icon(Icons.Default.Refresh, contentDescription = "Recarregar", tint = NexNeon)
            }
        },
    ) {
        when {
            loading -> NexLoadingState("Carregando suplementos...")
            error != null -> NexErrorState(error.orEmpty(), onRetry = ::load)
            supplements.isEmpty() -> NexEmptyState("Sem suplementos", "Nenhum protocolo ativo foi encontrado.")
            else -> LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(supplements, key = { it.id }) { item ->
                    NexCard {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(item.name, color = Color.White, fontWeight = FontWeight.Black)
                                item.smartStack?.name?.let {
                                    Text("Stack: $it", color = NexNeon, modifier = Modifier.padding(top = 2.dp))
                                }
                                listOfNotNull(
                                    item.dosage?.let { d -> "Dose: $d ${item.unit.orEmpty()}".trim() },
                                    item.frequency?.let { "Frequencia: $it" },
                                    item.timeOfDay?.let { "Horario: $it" },
                                    item.lastTakenAt?.let { "Ultima tomada: $it" },
                                ).forEach { line ->
                                    Text(line, color = NexMuted, modifier = Modifier.padding(top = 2.dp))
                                }
                                item.observations?.let {
                                    Text(it, color = NexMuted, modifier = Modifier.padding(top = 4.dp))
                                }
                            }
                            TextButton(
                                onClick = {
                                    loggingId = item.id
                                    scope.launch {
                                        repository.logTaken(item.id)
                                            .onSuccess { load() }
                                            .onFailure { error = friendlyError(it) }
                                        loggingId = null
                                    }
                                },
                                enabled = loggingId == null,
                            ) {
                                Icon(Icons.Default.CheckCircle, contentDescription = null, tint = NexNeon)
                                Text(
                                    if (loggingId == item.id) "..." else "Tomado",
                                    color = NexNeon,
                                    modifier = Modifier.padding(start = 4.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
