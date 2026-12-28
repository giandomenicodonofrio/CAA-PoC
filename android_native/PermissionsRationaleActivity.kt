package com.giandomenicodonofrio.aac_adaptive_poc

import android.app.Activity
import android.os.Bundle
import android.app.AlertDialog

class PermissionsRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AlertDialog.Builder(this)
            .setTitle("CAA-PoC · Privacy dati cardiaci")
            .setMessage("PoC sperimentale, non dispositivo clinico. I permessi di lettura frequenza cardiaca e HRV sono facoltativi. " +
                "L’app legge soltanto su richiesta la finestra di una sessione esplicitamente abilitata. " +
                "I dati confermati vengono salvati localmente, esclusi dalle regole di backup Android; nessun invio a server dell’app. " +
                "Il CSV esportato non è cifrato. Puoi cancellare i dati dalla sessione o revocare i permessi in Health Connect. " +
                "La revoca non cancella le copie già salvate. Non vengono fatte diagnosi o inferenze sullo stress.")
            .setPositiveButton("Chiudi") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
