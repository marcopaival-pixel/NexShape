package br.com.nexshape.academia.ui.health

import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.ui.platform.LocalContext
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
import br.com.nexshape.academia.data.api.BodyAssessmentDto
import br.com.nexshape.academia.data.api.MedicalDocumentsData
import br.com.nexshape.academia.data.repository.EvolutionRepository
import br.com.nexshape.academia.data.repository.MedicalDocumentsRepository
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
fun ExamsMeasuresScreen(modifier: androidx.compose.ui.Modifier = androidx.compose.ui.Modifier) {
    val evolutionRepository = remember { EvolutionRepository() }
    val documentsRepository = remember { MedicalDocumentsRepository() }
    val scope = rememberCoroutineScope()

    var assessments by remember { mutableStateOf<List<BodyAssessmentDto>>(emptyList()) }
    var documents by remember { mutableStateOf<MedicalDocumentsData?>(null) }
    var loading by remember { mutableStateOf(true) }
    var downloadingId by remember { mutableStateOf<Int?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current

    fun load() {
        loading = true
        error = null
        scope.launch {
            evolutionRepository.assessments()
                .onSuccess { assessments = it }
                .onFailure { error = friendlyError(it) }
            documentsRepository.getDocuments()
                .onSuccess { documents = it }
                .onFailure { if (error == null) error = friendlyError(it) }
            loading = false
        }
    }

    LaunchedEffect(Unit) { load() }

    NexShapeScreen(
        title = "Avaliacoes e Exames",
        subtitle = "Medidas, exames, documentos clinicos e evolucao em um so lugar.",
        modifier = modifier,
    ) {
        when {
            loading -> NexLoadingState("Carregando avaliacoes e exames...")
            error != null -> NexErrorState(error.orEmpty(), onRetry = ::load)
            assessments.isEmpty() && documents == null -> NexEmptyState("Sem registros", "Nenhum exame ou medida encontrado.")
            else -> LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                item {
                    NexCard {
                        Icon(Icons.Default.MonitorHeart, contentDescription = null, tint = NexNeon)
                        Text("Medidas recentes", color = Color.White, fontWeight = FontWeight.Black)
                    }
                }
                if (assessments.isEmpty()) {
                    item { NexEmptyState("Sem avaliacoes", "Registre medidas em Minha Evolucao ou aguarde seu profissional.") }
                } else {
                    items(assessments.take(5), key = { it.id }) { item ->
                        NexCard {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(item.assessmentDate, color = Color.White, fontWeight = FontWeight.Black)
                                    item.weightKg?.let { Text("Peso: $it kg", color = NexMuted) }
                                    item.bfPercent?.let { Text("Gordura: $it%", color = NexMuted) }
                                    item.musclePercent?.let { Text("Musculo: $it%", color = NexMuted) }
                                    item.notes?.let { Text(it, color = NexMuted) }
                                }
                                TextButton(
                                    onClick = {
                                        downloadingId = item.id
                                        scope.launch {
                                            evolutionRepository.downloadAssessmentPdf(item.id)
                                                .onSuccess { body ->
                                                    saveAssessmentPdf(context, "avaliacao-${item.id}.pdf", body.bytes())
                                                }
                                                .onFailure {
                                                    Toast.makeText(context, "Erro ao baixar PDF: ${it.message}", Toast.LENGTH_LONG).show()
                                                }
                                            downloadingId = null
                                        }
                                    },
                                    enabled = downloadingId == null,
                                ) {
                                    Text(
                                        if (downloadingId == item.id) "..." else "PDF",
                                        color = NexNeon,
                                    )
                                }
                            }
                        }
                    }
                }
                item {
                    NexCard {
                        Icon(Icons.Default.Description, contentDescription = null, tint = NexNeon)
                        Text("Documentos e exames", color = Color.White, fontWeight = FontWeight.Black)
                        val count = documents?.let { it.reports.size + it.prescriptions.size + it.certificates.size } ?: 0
                        Text("$count documento(s) disponiveis.", color = NexMuted)
                        documents?.reports.orEmpty().take(3).forEach {
                            Text("Laudo: ${it.title}", color = NexMuted)
                        }
                        documents?.prescriptions.orEmpty().take(2).forEach {
                            Text("Receita: ${it.title}", color = NexMuted)
                        }
                        documents?.certificates.orEmpty().take(2).forEach {
                            Text("Atestado: ${it.title}", color = NexMuted)
                        }
                    }
                }
            }
        }
    }
}

private fun saveAssessmentPdf(context: Context, filename: String, bytes: ByteArray) {
    try {
        val resolver = context.contentResolver
        val contentValues = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
        if (uri != null) {
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
            Toast.makeText(context, "$filename salvo em Downloads!", Toast.LENGTH_LONG).show()
        } else {
            Toast.makeText(context, "Erro ao salvar PDF", Toast.LENGTH_SHORT).show()
        }
    } catch (e: Exception) {
        Toast.makeText(context, "Falha ao baixar: ${e.message}", Toast.LENGTH_LONG).show()
    }
}
