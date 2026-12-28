package br.com.nexshape.academia.ui.navigation

import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

data class ResetPasswordPayload(
    val token: String,
    val email: String,
)

object ResetPasswordDeepLink {
    var pending by mutableStateOf<ResetPasswordPayload?>(null)
        private set

    fun consume(): ResetPasswordPayload? {
        val value = pending
        pending = null
        return value
    }

    fun handleIntent(intent: Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme != "nexshape" || uri.host != "reset-password") return

        val token = uri.getQueryParameter("token")?.trim().orEmpty()
        val email = uri.getQueryParameter("email")?.trim().orEmpty()
        if (token.isBlank() || email.isBlank()) return

        pending = ResetPasswordPayload(token = token, email = email)
    }

    fun fromWebUrl(uri: Uri): ResetPasswordPayload? {
        val token = uri.getQueryParameter("token")?.trim().orEmpty()
        val email = uri.getQueryParameter("email")?.trim().orEmpty()
        if (token.isBlank() || email.isBlank()) return null
        return ResetPasswordPayload(token = token, email = email)
    }
}
