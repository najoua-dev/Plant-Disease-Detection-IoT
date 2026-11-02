// ============================================================
//  plant_disease_esp32.ino  — VERSION FINALE
//  Détection maladies des plantes — ESP32-CAM AI Thinker
//
//  Changements vs version précédente :
//   [1] Premier démarrage → capture immédiate sans vérif heure
//       (via RTC_DATA_ATTR qui persiste à travers deep sleep)
//   [2] Chargement du modèle depuis la carte microSD
//   [3] Prétraitement aligné avec Keras MobileNetV2 :
//       pixel → (pixel/127.5 - 1.0) → quantisé INT8
//   [4] Tensor arena ajustable facilement (TENSOR_ARENA_SIZE)
//
//  Bibliothèques à installer (Gestionnaire de bibliothèques) :
//    - WiFiManager by tzapu            v2.0.17+
//    - Firebase ESP32 Client by mobizt v4.4.x
//    - Chirale_TensorFlowLite (en-tête Chirale_TensorFlowLite.h)
//    - ArduinoJson                     v7.x
//
//  Board : AI Thinker ESP32-CAM
//  Partition : Tools → Partition Scheme → Huge APP (3MB No OTA)
//
//  Copier le modèle compatible sous le nom /model.tflite à la racine
//  de la carte microSD. Voir le README du dépôt pour Firebase.
// ============================================================

#include <Arduino.h>
#include <WiFi.h>
#include <WiFiManager.h>
#include <time.h>
#include <SD_MMC.h>
#include <FirebaseESP32.h>
#include "esp_camera.h"
#include "esp_sleep.h"
#include <Chirale_TensorFlowLite.h>
#include "tensorflow/lite/micro/all_ops_resolver.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/schema/schema_generated.h"
#include "firebase_config.h"  // fichier local créé depuis l'exemple

#include <Preferences.h>
Preferences prefs;

char user_email[64] = "";
WiFiManagerParameter custom_email("email", "Email utilisateur (app)", "", 63);

// ── Forward declaration struct résultat ─────────────────────
struct ResultatInference {
    int   classe;
    float confiance;
};

// Heures de capture (UTC+1 Maroc)
const int HEURE_CAPTURE_1 = 8;   // 08:00
const int HEURE_CAPTURE_2 = 14;  // 14:00
const int MARGE_MINUTES   = 5;   // fenêtre ±5 min

// NTP
#define NTP_SERVER      "pool.ntp.org"
#define GMT_OFFSET_SEC  3600   // UTC+1
#define DAYLIGHT_OFFSET 0

// WiFiManager
#define WIFI_AP_NAME    "PlantCam-Setup"
#define WIFI_TIMEOUT    180
#define RESET_BTN_PIN   0      // GPIO0 maintenu au boot = reset WiFi

// Seuil confiance pour alerte
#define SEUIL_CONFIANCE 75.0f

// Chemin modèle sur SD
#define MODEL_PATH      "/model.tflite"

// Tensor arena — augmenter si "AllocateTensors failed" dans Serial
// MobileNetV2 alpha=0.75 INT8 : 512KB normalement suffisant


const int TENSOR_ARENA_SIZE = 1600 * 1024;

// ============================================================
//  [NOUVEAU] RTC MEMORY — persiste à travers le deep sleep
//  premier_demarrage = true  → capture immédiate
//  premier_demarrage = false → vérifier l'heure avant capture
// ============================================================
RTC_DATA_ATTR bool premier_demarrage = true;

// ============================================================
//  CLASSES DU MODÈLE — 26 classes Master Plant Disease Dataset
//  Ordre EXACT de train_generator.class_indices
// ============================================================
const char* CLASS_NAMES[] = {
    "Apple - Healthy",
    "Apple - Rust",
    "Apple - apple black rot",
    "Apple - apple scab",
    "Blueberry - Healthy",
    "Grape - Black Rot",
    "Grape - Healthy",
    "Peach - Healthy",
    "Potato - Early Blight",
    "Potato - Healthy",
    "Potato - Late Blight",
    "Raspberry - Healthy",
    "Soybean - Healthy",
    "Squash - Powdery Mildew",
    "Strawberry - Healthy",
    "Strawberry - strawberry leaf scorch",
    "Tomato - Bacterial Spot",
    "Tomato - Early Blight",
    "Tomato - Healthy",
    "Tomato - Late Blight",
    "Tomato - Leaf Mold",
    "Tomato - Mosaic Virus",
    "Tomato - Septoria Leaf Spot",
    "Tomato - Spider Mites",
    "Tomato - Target Spot",
    "Tomato - Yellow Leaf Curl Virus"
};
const int NUM_CLASSES = 26;

// ============================================================
//  TRAITEMENTS PAR MOT-CLÉ
// ============================================================
String obtenirTraitement(String maladie) {
    String m = maladie;
    m.toLowerCase();
    if (m.indexOf("healthy") >= 0) return "Aucun traitement necessaire.";
    if (m.indexOf("blight")  >= 0) return "Appliquer mancozebe ou chlorothalonil.";
    if (m.indexOf("rot")     >= 0) return "Retirer parties infectees, fongicide cuivrique.";
    if (m.indexOf("rust")    >= 0) return "Appliquer fongicide triazole.";
    if (m.indexOf("mildew")  >= 0) return "Appliquer soufre micronise ou fongicide systemique.";
    if (m.indexOf("spot")    >= 0) return "Retirer feuilles infectees, fongicide cuivrique.";
    if (m.indexOf("virus")   >= 0) return "Aucun traitement curatif, retirer plants infectes.";
    if (m.indexOf("mites")   >= 0) return "Appliquer acaricide, augmenter humidite.";
    if (m.indexOf("mold")    >= 0) return "Ameliorer ventilation, fongicide cuivrique.";
    if (m.indexOf("scorch")  >= 0) return "Ameliorer irrigation, apporter potassium.";
    return "Consulter un specialiste agricole.";
}

// ============================================================
//  BROCHAGE ESP32-CAM AI Thinker
// ============================================================
#define CAM_PIN_PWDN    32
#define CAM_PIN_RESET   -1
#define CAM_PIN_XCLK     0
#define CAM_PIN_SIOD    26
#define CAM_PIN_SIOC    27
#define CAM_PIN_D7      35
#define CAM_PIN_D6      34
#define CAM_PIN_D5      39
#define CAM_PIN_D4      36
#define CAM_PIN_D3      21
#define CAM_PIN_D2      19
#define CAM_PIN_D1      18
#define CAM_PIN_D0       5
#define CAM_PIN_VSYNC   25
#define CAM_PIN_HREF    23
#define CAM_PIN_PCLK    22

// ============================================================
//  VARIABLES GLOBALES
// ============================================================
const tflite::Model*      tflite_model  = nullptr;
tflite::MicroInterpreter* interpreter   = nullptr;
TfLiteTensor*             input_tensor  = nullptr;
TfLiteTensor*             output_tensor = nullptr;
uint8_t*                  tensor_arena  = nullptr;
uint8_t*                  model_buffer  = nullptr;

FirebaseData   fbData;
FirebaseConfig fbConfig;
FirebaseAuth   fbAuth;

String CAMERA_ID = "";

// ============================================================
//  UTILITAIRES
// ============================================================
String genererCameraId() {
    uint8_t mac[6];
    esp_read_mac(mac, ESP_MAC_WIFI_STA);
    char id[20];
    snprintf(id, sizeof(id), "CAM_%02X%02X%02X", mac[3], mac[4], mac[5]);
    return String(id);
}

void dormirNSecondes(uint64_t sec) {
    Serial.printf("\n[SLEEP] Deep sleep %lluh %llum...\n",
                  sec / 3600, (sec % 3600) / 60);
    Serial.flush();
    esp_sleep_enable_timer_wakeup(sec * 1000000ULL);
    esp_deep_sleep_start();
}

void dormirNHeures(int h) {
    dormirNSecondes((uint64_t)h * 3600);
}

// ============================================================
//  INITIALISATION CAMÉRA
// ============================================================
bool initCamera() {
    camera_config_t cfg;
    cfg.ledc_channel = LEDC_CHANNEL_0;
    cfg.ledc_timer   = LEDC_TIMER_0;
    cfg.pin_d0       = CAM_PIN_D0;
    cfg.pin_d1       = CAM_PIN_D1;
    cfg.pin_d2       = CAM_PIN_D2;
    cfg.pin_d3       = CAM_PIN_D3;
    cfg.pin_d4       = CAM_PIN_D4;
    cfg.pin_d5       = CAM_PIN_D5;
    cfg.pin_d6       = CAM_PIN_D6;
    cfg.pin_d7       = CAM_PIN_D7;
    cfg.pin_xclk     = CAM_PIN_XCLK;
    cfg.pin_pclk     = CAM_PIN_PCLK;
    cfg.pin_vsync    = CAM_PIN_VSYNC;
    cfg.pin_href     = CAM_PIN_HREF;
    cfg.pin_sscb_sda = CAM_PIN_SIOD;
    cfg.pin_sscb_scl = CAM_PIN_SIOC;
    cfg.pin_pwdn     = CAM_PIN_PWDN;
    cfg.pin_reset    = CAM_PIN_RESET;
    cfg.xclk_freq_hz = 20000000;
    cfg.pixel_format = PIXFORMAT_JPEG;

    if (psramFound()) {
        cfg.frame_size   = FRAMESIZE_QVGA;  // 320x240
        cfg.jpeg_quality = 12;
        cfg.fb_count     = 1;
    } else {
        cfg.frame_size   = FRAMESIZE_QQVGA; // 160x120
        cfg.jpeg_quality = 15;
        cfg.fb_count     = 1;
    }

    if (esp_camera_init(&cfg) != ESP_OK) {
        Serial.println("[CAM] ERREUR initialisation");
        return false;
    }

    // Auto-exposition et balance des blancs
    sensor_t* s = esp_camera_sensor_get();
    s->set_whitebal(s, 1);
    s->set_awb_gain(s, 1);
    s->set_exposure_ctrl(s, 1);
    s->set_aec2(s, 1);
    s->set_gain_ctrl(s, 1);

    Serial.println("[CAM] OK");
    return true;
}

// ============================================================
//  [MODIFIÉ] CHARGEMENT MODÈLE
//  Essaie d'abord depuis la flash (si compilé en tableau C),
//  sinon charge depuis la carte SD.
//  Pour cette version : chargement depuis SD uniquement.
//  Si tu veux embarquer en flash : voir commentaire en haut.
// ============================================================
bool chargerModele() {
    // ── [SD] Modèle chargé depuis la carte microSD
    //    model.tflite doit être à la racine de la SD
    
    Serial.println("[MODEL] Chargement depuis SD...");

    if (!SD_MMC.begin()) {
        Serial.println("[SD] ERREUR — carte non détectée");
        Serial.println("     Vérifiez l'insertion de la microSD");
        return false;
    }
    Serial.println("[SD] OK");

    File f = SD_MMC.open(MODEL_PATH, FILE_READ);
    if (!f) {
        Serial.println("[MODEL] ERREUR — " + String(MODEL_PATH) + " introuvable");
        Serial.println("        Copiez model.tflite à la racine de la SD");
        return false;
    }

    size_t model_size = f.size();
    Serial.printf("[MODEL] Taille : %.2f MB\n", model_size / 1048576.0f);

    if (psramFound()) {
        model_buffer = (uint8_t*) ps_malloc(model_size);
    } else {
        model_buffer = (uint8_t*) malloc(model_size);
    }

    if (!model_buffer) {
        Serial.println("[MODEL] ERREUR — mémoire insuffisante");
        f.close();
        return false;
    }

    size_t lus = 0;
    while (lus < model_size) {
        size_t bloc = min((size_t)8192, model_size - lus);
        size_t n    = f.read(model_buffer + lus, bloc);
        lus += n;
        if (lus % (512 * 1024) == 0) {
            Serial.printf("[MODEL] Lu : %d%%\n", (int)(lus * 100 / model_size));
        }
    }
    f.close();
    Serial.println("[MODEL] Lecture SD terminée");

    tflite_model = tflite::GetModel(model_buffer);
    if (tflite_model->version() != TFLITE_SCHEMA_VERSION) {
        Serial.printf("[MODEL] ERREUR version : %d vs %d attendu\n",
                      tflite_model->version(), TFLITE_SCHEMA_VERSION);
        return false;
    }

    // Allouer tensor arena en PSRAM si disponible
    if (psramFound()) {
        tensor_arena = (uint8_t*) ps_malloc(TENSOR_ARENA_SIZE);
    } else {
        tensor_arena = (uint8_t*) malloc(TENSOR_ARENA_SIZE);
    }

    if (!tensor_arena) {
        Serial.printf("[MODEL] ERREUR — arena %dKB insuffisante\n",
                      TENSOR_ARENA_SIZE / 1024);
        return false;
    }

    // Créer interpréteur
    static tflite::AllOpsResolver resolver;
    static tflite::MicroInterpreter static_interp(
        tflite_model, resolver, tensor_arena, TENSOR_ARENA_SIZE
    );
    interpreter = &static_interp;

    if (interpreter->AllocateTensors() != kTfLiteOk) {
        Serial.println("[MODEL] ERREUR AllocateTensors");
        Serial.println("        Essayez d'augmenter TENSOR_ARENA_SIZE");
        return false;
    }

    input_tensor  = interpreter->input(0);
    output_tensor = interpreter->output(0);

    Serial.printf("[MODEL] OK — input [%d,%d,%d,%d] dtype:%d\n",
        input_tensor->dims->data[0], input_tensor->dims->data[1],
        input_tensor->dims->data[2], input_tensor->dims->data[3],
        input_tensor->type);
    Serial.printf("[MODEL] Arena utilisée : %d KB / %d KB\n",
        (int)(interpreter->arena_used_bytes() / 1024),
        TENSOR_ARENA_SIZE / 1024);

    return true;
}

// ============================================================
//  CONNEXION WIFI — WiFiManager
// ============================================================
bool connecterWiFi() {
    // ── Fenêtre de détection du bouton IO0 APRÈS démarrage normal ──
    // Le chip doit déjà avoir démarré normalement (GPIO0 = HIGH au reset,
    // sinon on entre en mode flashage). On vérifie ensuite, pendant 3
    // secondes, si l'utilisateur appuie sur IO0 pour effacer la config.
    pinMode(RESET_BTN_PIN, INPUT_PULLUP);
    Serial.println("[WIFI] Appuyez sur IO0 maintenant pour reconfigurer WiFi/utilisateur (3s)...");

    unsigned long debut = millis();
    bool bouton_presse = false;
    while (millis() - debut < 3000) {
        if (digitalRead(RESET_BTN_PIN) == LOW) {
            bouton_presse = true;
            break;
        }
        delay(50);
    }

    if (bouton_presse) {
        Serial.println("[WIFI] Reset config WiFi + utilisateur...");
        WiFiManager wm;
        wm.resetSettings();
        prefs.begin("plantcam", false);
        prefs.clear();
        prefs.end();
        Serial.println("[WIFI] Config effacée — redémarrage");
        delay(1000);
        ESP.restart();
    }

    // ── reste de la fonction inchangé ──
    prefs.begin("plantcam", true);
    String saved_email = prefs.getString("email", "");
    prefs.end();
    saved_email.toCharArray(user_email, sizeof(user_email));

    WiFiManager wm;
    wm.setConfigPortalTimeout(WIFI_TIMEOUT);
    wm.setConnectTimeout(30);
    wm.setSaveConnectTimeout(30);

    custom_email.setValue(user_email, sizeof(user_email));
    wm.addParameter(&custom_email);

    Serial.println("[WIFI] Connexion...");
    if (!wm.autoConnect(WIFI_AP_NAME)) {
        Serial.println("[WIFI] Échec connexion");
        return false;
    }

    strncpy(user_email, custom_email.getValue(), sizeof(user_email) - 1);
    if (strlen(user_email) > 0) {
        prefs.begin("plantcam", false);
        prefs.putString("email", user_email);
        prefs.end();
    }

    Serial.println("[WIFI] Connecté : " + WiFi.localIP().toString());
    Serial.println("[WIFI] Utilisateur : " + String(user_email));
    return true;
}

// ============================================================
//  SYNCHRONISATION NTP
// ============================================================
bool syncNTP() {
    Serial.println("[NTP] Synchronisation...");
    configTime(GMT_OFFSET_SEC, DAYLIGHT_OFFSET, NTP_SERVER);

    struct tm t;
    int essais = 0;
    while (!getLocalTime(&t) && essais < 30) {
        delay(500);
        essais++;
    }

    if (essais >= 30) {
        Serial.println("[NTP] ERREUR — serveur inaccessible");
        return false;
    }

    char buf[30];
    strftime(buf, sizeof(buf), "%d/%m/%Y %H:%M:%S", &t);
    Serial.println("[NTP] Heure : " + String(buf));
    return true;
}

// ============================================================
//  LOGIQUE HEURES DE CAPTURE
// ============================================================
bool estHeureCapture(struct tm* t) {
    int min_total = t->tm_hour * 60 + t->tm_min;
    int c1 = HEURE_CAPTURE_1 * 60;  // 480 min
    int c2 = HEURE_CAPTURE_2 * 60;  // 840 min
    bool dans_c1 = abs(min_total - c1) <= MARGE_MINUTES;
    bool dans_c2 = abs(min_total - c2) <= MARGE_MINUTES;

    if (dans_c1 || dans_c2) {
        Serial.printf("[HEURE] Fenêtre capture détectée (%02d:%02d)\n",
                      t->tm_hour, t->tm_min);
        return true;
    }
    return false;
}

uint64_t secondesJusquaProchainCapture(struct tm* t) {
    int maintenant = t->tm_hour * 3600 + t->tm_min * 60 + t->tm_sec;
    int c1 = HEURE_CAPTURE_1 * 3600;
    int c2 = HEURE_CAPTURE_2 * 3600;

    int prochaine;
    if      (maintenant < c1 - MARGE_MINUTES * 60) prochaine = c1;
    else if (maintenant < c2 - MARGE_MINUTES * 60) prochaine = c2;
    else prochaine = c1 + 24 * 3600;  // demain 08:00

    uint64_t sec = (uint64_t)(prochaine - maintenant);
    Serial.printf("[HEURE] Prochaine capture dans %lluh %llum\n",
                  sec / 3600, (sec % 3600) / 60);
    return sec;
}

// ============================================================
//  REDIMENSIONNEMENT nearest-neighbor (RGB)
// ============================================================
void redimensionner(uint8_t* src, int sw, int sh,
                    uint8_t* dst, int dw, int dh) {
    for (int y = 0; y < dh; y++) {
        for (int x = 0; x < dw; x++) {
            int sx = x * sw / dw;
            int sy = y * sh / dh;
            int si = (sy * sw + sx) * 3;
            int di = (y * dw + x) * 3;
            dst[di]     = src[si];
            dst[di + 1] = src[si + 1];
            dst[di + 2] = src[si + 2];
        }
    }
}

// ============================================================
//  INFÉRENCE TFLITE
//  [ALIGNÉ] Prétraitement identique à Keras :
//    mobilenet_v2.preprocess_input = (pixel / 127.5) - 1.0
//  Puis quantisation INT8 : int8 = float / scale + zero_point
// ============================================================


ResultatInference lancerInference(camera_fb_t* fb) {
    ResultatInference pred = {-1, 0.0f};
    const int IN_W = 224, IN_H = 224;

    // ── Décoder JPEG → RGB888 ────────────────────────────────
    uint8_t* rgb_buf = nullptr;
    if (psramFound()) {
        rgb_buf = (uint8_t*) ps_malloc((size_t)fb->width * fb->height * 3);
    } else {
        rgb_buf = (uint8_t*) malloc((size_t)fb->width * fb->height * 3);
    }

    if (!rgb_buf) {
        Serial.println("[INF] ERREUR malloc rgb_buf");
        return pred;
    }

    // fmt2rgb888 : décode JPEG en RGB888
    bool ok = fmt2rgb888(fb->buf, fb->len, PIXFORMAT_JPEG, rgb_buf);
    if (!ok) {
        Serial.println("[INF] ERREUR décodage JPEG");
        free(rgb_buf);
        return pred;
    }
    Serial.printf("[INF] Image décodée : %dx%d\n", fb->width, fb->height);

    // ── Redimensionner à 224×224 ─────────────────────────────
    uint8_t* resized = nullptr;
    if (psramFound()) {
        resized = (uint8_t*) ps_malloc(IN_W * IN_H * 3);
    } else {
        resized = (uint8_t*) malloc(IN_W * IN_H * 3);
    }

    if (!resized) {
        Serial.println("[INF] ERREUR malloc resized");
        free(rgb_buf);
        return pred;
    }

    redimensionner(rgb_buf, fb->width, fb->height, resized, IN_W, IN_H);
    free(rgb_buf);

    // ── [ALIGNÉ] Prétraitement MobileNetV2 + quantisation INT8
    //  Keras : preprocess_input → (pixel / 127.5) - 1.0 → [-1, +1]
    //  ESP32 : même formule + quantisation pour INT8
    //  Formule quantisation : int8 = float32 / scale + zero_point
    // ─────────────────────────────────────────────────────────
    int8_t* input_data = input_tensor->data.int8;
    float   scale      = input_tensor->params.scale;
    int     zp         = input_tensor->params.zero_point;

    Serial.printf("[INF] Input scale=%.6f zp=%d\n", scale, zp);

    for (int i = 0; i < IN_W * IN_H * 3; i++) {
        // Étape 1 : normalisation identique à Keras
        float pixel_norm = ((float)resized[i] / 127.5f) - 1.0f;
        // Étape 2 : quantisation float → int8
        int val = (int)(pixel_norm / scale) + zp;
        // Clamp pour éviter overflow
        input_data[i] = (int8_t)(val < -128 ? -128 : val > 127 ? 127 : val);
    }
    free(resized);

    // ── Inférence ────────────────────────────────────────────
    unsigned long t0 = millis();
    if (interpreter->Invoke() != kTfLiteOk) {
        Serial.println("[INF] ERREUR Invoke");
        return pred;
    }
    unsigned long duree = millis() - t0;
    Serial.printf("[INF] Temps inférence : %lums\n", duree);

    // ── Dequantifier sortie INT8 → float ─────────────────────
    int8_t* out_data = output_tensor->data.int8;
    float   s_out    = output_tensor->params.scale;
    int     zp_out   = output_tensor->params.zero_point;

    float scores[NUM_CLASSES];
    for (int i = 0; i < NUM_CLASSES; i++) {
        scores[i] = (out_data[i] - zp_out) * s_out;
    }

    // ── Top-3 pour debug ─────────────────────────────────────
    float tmp[NUM_CLASSES];
    memcpy(tmp, scores, sizeof(scores));
    Serial.println("[INF] Top-3 :");
    for (int k = 0; k < 3; k++) {
        int best = 0;
        for (int i = 1; i < NUM_CLASSES; i++)
            if (tmp[i] > tmp[best]) best = i;
        Serial.printf("       %d. %s : %.1f%%\n",
                      k + 1, CLASS_NAMES[best], tmp[best] * 100.0f);
        if (k == 0) {
            pred.classe    = best;
            pred.confiance = tmp[best] * 100.0f;
        }
        tmp[best] = -999.0f;
    }

    return pred;
}

// ============================================================
//  FIREBASE — Enregistrement caméra
// ============================================================
void enregistrerCamera() {
    String path = "cameras/" + CAMERA_ID;

    // Vérifier si la caméra existe déjà
    if (Firebase.getJSON(fbData, path)) {
        // La caméra existe déjà → ne toucher qu'au proprietaire et last_seen,
        // sans écraser nom/configuree/plantes définis par l'utilisateur
        FirebaseJson json;
        json.set("proprietaire", user_email);
        json.set("last_seen",    (int)time(nullptr));
        if (Firebase.updateNode(fbData, path, json)) {
            Serial.println("[FB] Camera mise à jour (proprietaire/last_seen) OK");
        } else {
            Serial.println("[FB] Erreur update : " + fbData.errorReason());
        }
    } else {
        // Première fois → créer avec valeurs par défaut
        FirebaseJson json;
        json.set("nom",                "Non configuree");
        json.set("configuree",         false);
        json.set("proprietaire",       user_email);
        json.set("premiere_connexion", (int)time(nullptr));
        json.set("last_seen",          (int)time(nullptr));
        json.set("schedule",
            String(HEURE_CAPTURE_1) + ":00," + String(HEURE_CAPTURE_2) + ":00");

        if (Firebase.updateNode(fbData, path, json)) {
            Serial.println("[FB] Camera enregistree (nouvelle) OK");
        } else {
            Serial.println("[FB] Erreur : " + fbData.errorReason());
        }
    }
}

// ============================================================
//  FIREBASE — Envoi résultat
// ============================================================
void envoyerResultat(const ResultatInference& pred) {
    if (pred.classe < 0 || pred.classe >= NUM_CLASSES) return;

    String maladie  = String(CLASS_NAMES[pred.classe]);
    bool   sain     = maladie.indexOf("Healthy") >= 0 ||
                      maladie.indexOf("healthy") >= 0;
    bool   alerte   = !sain && pred.confiance >= SEUIL_CONFIANCE;
    String trait    = obtenirTraitement(maladie);

    Serial.println("\n[RESULT] ========================");
    Serial.println("[RESULT] Maladie   : " + maladie);
    Serial.printf( "[RESULT] Confiance : %.1f%%\n", pred.confiance);
    Serial.println("[RESULT] Alerte    : " + String(alerte ? "OUI" : "non"));
    Serial.println("[RESULT] Traitement: " + trait);
    Serial.println("[RESULT] ========================");

    FirebaseJson json;
    json.set("maladie",    maladie.c_str());
    json.set("confiance",  (double)pred.confiance);
    json.set("traitement", trait.c_str());
    json.set("timestamp",  (int)time(nullptr));
    json.set("alerte",     alerte);

    String alertePath = "alertes/" + CAMERA_ID;
    if (Firebase.pushJSON(fbData, alertePath, json)) {
        Serial.println("[FB] Alerte envoyée OK");
    } else {
        Serial.println("[FB] Erreur envoi : " + fbData.errorReason());
    }

    // Mettre à jour last_seen
    Firebase.setInt(fbData, "cameras/" + CAMERA_ID + "/last_seen",
                    (int)time(nullptr));
}

// ============================================================
//  SETUP — exécuté à chaque réveil du deep sleep
// ============================================================
void setup() {
    Serial.begin(115200);
    delay(300);
    Serial.println("### Plant Disease Detector ###");

    Serial.println("\n========================================");
    Serial.println("  PlantCam — Démarrage");
    if (premier_demarrage) {
        Serial.println("  MODE : Premier démarrage → capture immédiate");
    } else {
        Serial.println("  MODE : Réveil deep sleep → vérif heure");
    }
    Serial.println("========================================\n");

    CAMERA_ID = genererCameraId();
    Serial.println("[ID] " + CAMERA_ID);

    // Info PSRAM
    if (psramFound()) {
        Serial.printf("[MEM] PSRAM : %d KB libres\n",
                      ESP.getFreePsram() / 1024);
    } else {
        Serial.println("[MEM] ATTENTION : pas de PSRAM détectée !");
    }

    // ── WiFi ─────────────────────────────────────────────────
    if (!connecterWiFi()) {
        dormirNHeures(1);
        return;
    }

    // ── NTP ──────────────────────────────────────────────────
    if (!syncNTP()) {
        dormirNHeures(1);
        return;
    }

    // ── [MODIFIÉ] Vérification heure ─────────────────────────
    struct tm t;
    getLocalTime(&t);

    bool faire_capture = false;

    if (premier_demarrage) {
        // Premier démarrage → toujours capturer
        Serial.println("[HEURE] Premier démarrage → capture immédiate");
        faire_capture    = true;
        premier_demarrage = false;  // stocker en RTC pour les prochains réveils
    } else {
        // Réveils suivants → vérifier l'heure
        faire_capture = estHeureCapture(&t);
        if (!faire_capture) {
            Serial.println("[HEURE] Pas l'heure d'une capture");
            uint64_t sec = secondesJusquaProchainCapture(&t);
            dormirNSecondes(sec);
            return;
        }
    }

    Serial.println("[HEURE] Capture autorisée !");

    // ── Firebase ─────────────────────────────────────────────
    fbConfig.api_key = FIREBASE_API_KEY;
    fbConfig.database_url = FIREBASE_DATABASE_URL;
    fbAuth.user.email = FIREBASE_USER_EMAIL;
    fbAuth.user.password = FIREBASE_USER_PASSWORD;
    Firebase.begin(&fbConfig, &fbAuth);
    Firebase.reconnectWiFi(true);
    fbData.setResponseSize(4096);
    Serial.println("[FB] Authentification en cours...");
    const unsigned long debutAuth = millis();
    while (!Firebase.ready() && millis() - debutAuth < 30000UL) {
        delay(100);
    }
    if (!Firebase.ready()) {
        Serial.println("[FB] Échec authentification — vérifiez firebase_config.h");
        dormirNHeures(1);
        return;
    }
    Serial.println("[FB] Authentifié");

    Serial.println("[DEBUG] Avant enregistrerCamera");
    enregistrerCamera();
    Serial.println("[DEBUG] Après enregistrerCamera");

    // ── Caméra ───────────────────────────────────────────────
    Serial.println("[DEBUG] Avant initCamera");
    if (!initCamera()) {
        dormirNHeures(1);
        return;
    }

    // ── Modèle TFLite ────────────────────────────────────────
    if (!chargerModele()) {
        dormirNHeures(1);
        return;
    }

    // ── Capture photo ─────────────────────────────────────────
    Serial.println("\n[CAM] Capture...");
    delay(2000);  // Laisser l'auto-expo se stabiliser

    // Vider le buffer (premières images souvent trop sombres)
    camera_fb_t* fb = nullptr;
    for (int i = 0; i < 3; i++) {
        fb = esp_camera_fb_get();
        if (fb) esp_camera_fb_return(fb);
        delay(150);
    }

    // Capture finale
    fb = esp_camera_fb_get();
    if (!fb) {
        Serial.println("[CAM] ERREUR capture");
        dormirNHeures(1);
        return;
    }
    Serial.printf("[CAM] Image capturée : %d bytes (%dx%d)\n",
                  fb->len, fb->width, fb->height);

    // ── Inférence ────────────────────────────────────────────
    ResultatInference pred = lancerInference(fb);
    esp_camera_fb_return(fb);
    fb = nullptr;

    // ── Envoi Firebase ───────────────────────────────────────
    envoyerResultat(pred);

    // ── Libérer mémoire ──────────────────────────────────────
    if (model_buffer) { free(model_buffer); model_buffer = nullptr; }
    if (tensor_arena)  { free(tensor_arena); tensor_arena = nullptr; }

    // ── Deep sleep jusqu'à prochaine capture ─────────────────
    getLocalTime(&t);
    uint64_t sec = secondesJusquaProchainCapture(&t);
    dormirNSecondes(sec);
}

// ============================================================
//  LOOP — jamais atteint (deep sleep redémarre setup)
// ============================================================
void loop() {}
