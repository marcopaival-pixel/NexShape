package br.com.nexshape.academia.ui.profile

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import br.com.nexshape.academia.data.api.AiCreditPackageDto
import br.com.nexshape.academia.data.repository.AiCreditsRepository
import br.com.nexshape.academia.ui.components.NexCard
import br.com.nexshape.academia.ui.components.NexMuted
import br.com.nexshape.academia.ui.components.NexNeon
import br.com.nexshape.academia.ui.components.friendlyError
import kotlinx.coroutines.launch
import java.text.NumberFormat
import java.util.Locale

@Composable
fun AiCreditsSection(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val repository = remember { AiCreditsRepository() }
    var balance by remember { mutableStateOf<Int?>(null) }
    var packages by remember { mutableStateOf<List<AiCreditPackageDto>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var checkoutLoadingId by remember { mutableStateOf<Int?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val currency = remember { NumberFormat.getCurrencyInstance(Locale("pt", "BR")) }

    suspend fun reload() {
        loading = true
        error = null
        repository.balance()
            .onSuccess { balance = it.balance }
            .onFailure { error = friendlyError(it) }
        repository.packages()
            .onSuccess { packages = it }
            .onFailure { if (error == null) error = friendlyError(it) }
        loading = false
    }

    LaunchedEffect(Unit) { reload() }

    NexCard(modifier = modifier.fillMaxWidth()) {
        Text("Creditos de IA", color = Color.White, fontWeight = FontWeight.Black)
        Text(
            "Compre pacotes para analise de refeicoes, importacao de treinos e chat.",
            color = NexMuted,
            modifier = Modifier.padding(top = 4.dp),
        )

        when {
            loading -> CircularProgressIndicator(color = NexNeon, modifier = Modifier.padding(top = 12.dp))
            error != null -> Text(error.orEmpty(), color = Color(0xFFFF8A8A), modifier = Modifier.padding(top = 8.dp))
            else -> {
                Text(
                    "Saldo atual: ${balance ?: 0} creditos",
                    color = NexNeon,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(top = 10.dp),
                )
                message?.let {
                    Text(it, color = NexNeon, modifier = Modifier.padding(top = 8.dp))
                }
                if (packages.isEmpty()) {
                    Text("Nenhum pacote disponivel no momento.", color = NexMuted, modifier = Modifier.padding(top = 8.dp))
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 12.dp)) {
                        packages.forEach { pkg ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(pkg.name, color = Color.White, fontWeight = FontWeight.Bold)
                                    Text(
                                        "${pkg.credits} creditos • ${currency.format(pkg.price)}",
                                        color = NexMuted,
                                    )
                                }
                                Button(
                                    onClick = {
                                        checkoutLoadingId = pkg.id
                                        scope.launch {
                                            repository.checkout(pkg.id)
                                                .onSuccess { data ->
                                                    val url = data.checkoutUrl
                                                    if (!url.isNullOrBlank()) {
                                                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                                                        message = "Complete o pagamento no navegador."
                                                    } else if (data.status == "activated") {
                                                        message = "Creditos adicionados com sucesso."
                                                        reload()
                                                    } else {
                                                        message = "Checkout iniciado."
                                                    }
                                                }
                                                .onFailure { error = friendlyError(it) }
                                            checkoutLoadingId = null
                                        }
                                    },
                                    enabled = checkoutLoadingId == null,
                                    colors = ButtonDefaults.buttonColors(
                                        containerColor = NexNeon,
                                        contentColor = Color.Black,
                                    ),
                                ) {
                                    Text(
                                        if (checkoutLoadingId == pkg.id) "..." else "Comprar",
                                        fontWeight = FontWeight.Black,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
