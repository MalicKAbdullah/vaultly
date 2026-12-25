package dev.abdullah.vaultkey.fill

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.autofill.Dataset
import android.service.autofill.InlinePresentation
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import androidx.annotation.RequiresApi
import dev.abdullah.vaultkey.R

/** Datasets for the system autofill UI. */
@RequiresApi(Build.VERSION_CODES.O)
object DatasetFactory {

    fun presentation(context: Context, label: String): RemoteViews =
        RemoteViews(context.packageName, R.layout.vaultly_autofill_item).apply {
            setTextViewText(R.id.vaultly_autofill_text, label)
        }

    /**
     * A dataset that holds no values: tapping it runs [authentication], whose
     * result replaces it. Every fillable id is registered so the system
     * applies the result to all of them.
     */
    @Suppress("DEPRECATION")
    fun locked(
        context: Context,
        label: String,
        ids: List<AutofillId>,
        authentication: PendingIntent,
        inline: InlinePresentation?,
    ): Dataset {
        val presentation = presentation(context, label)
        return Dataset.Builder(presentation).apply {
            ids.forEach {
                if (inline != null) setValue(it, null, presentation, inline) else setValue(it, null, presentation)
            }
            setAuthentication(authentication.intentSender)
        }.build()
    }

    /** The dataset the authentication activity returns: [values] by field. */
    @Suppress("DEPRECATION")
    fun filled(context: Context, label: String, values: Map<AutofillId, String>): Dataset {
        val presentation = presentation(context, label)
        return Dataset.Builder(presentation).apply {
            values.forEach { (id, text) -> setValue(id, AutofillValue.forText(text), presentation) }
        }.build()
    }

    /**
     * Mutable, because the system adds the fill context. [intent] carries
     * its own identity (see [FillRequestIntents.forRequest]), so no request
     * replaces another's.
     */
    fun authIntent(context: Context, intent: Intent): PendingIntent {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getActivity(context, 0, intent, flags)
    }
}
