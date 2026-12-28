package br.com.nexshape.academia.ui.community

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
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
import br.com.nexshape.academia.data.api.CommunicationGroupDto
import br.com.nexshape.academia.data.repository.CommunicationGroupsRepository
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
fun CommunicationGroupsScreen(modifier: Modifier = Modifier) {
    val repository = remember { CommunicationGroupsRepository() }
    val scope = rememberCoroutineScope()
    var groups by remember { mutableStateOf<List<CommunicationGroupDto>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    fun load() {
        loading = true
        error = null
        scope.launch {
            repository.list()
                .onSuccess { groups = it }
                .onFailure { error = friendlyError(it) }
            loading = false
        }
    }

    LaunchedEffect(Unit) { load() }

    NexShapeScreen(
        title = "Grupos",
        subtitle = "Comunicacao com sua clinica e comunidade.",
        modifier = modifier,
        action = {
            IconButton(onClick = ::load, enabled = !loading) {
                Icon(Icons.Default.Refresh, contentDescription = "Recarregar", tint = NexNeon)
            }
        },
    ) {
        when {
            loading -> NexLoadingState("Carregando grupos...")
            error != null -> NexErrorState(error.orEmpty(), onRetry = ::load)
            groups.isEmpty() -> NexEmptyState("Sem grupos", "Voce ainda nao participa de grupos de comunicacao.")
            else -> LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(groups, key = { it.id }) { group ->
                    NexCard {
                        Icon(Icons.Default.Groups, contentDescription = null, tint = NexNeon)
                        Text(group.name, color = Color.White, fontWeight = FontWeight.Black, modifier = Modifier.padding(top = 6.dp))
                        group.description?.let {
                            Text(it, color = NexMuted, modifier = Modifier.padding(top = 4.dp))
                        }
                        Column(modifier = Modifier.padding(top = 6.dp)) {
                            Text(
                                if (group.isPrivate) "Grupo privado" else "Grupo aberto",
                                color = NexMuted,
                            )
                            Text(
                                if (group.canMembersSendMessages) "Membros podem enviar mensagens" else "Somente leitura",
                                color = NexMuted,
                                modifier = Modifier.padding(top = 2.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}
