# Plant Disease Detection — modèle de projet

Projet de détection de maladies des plantes composé de :

- une application Flutter Android (`plant_disease_app`) pour analyser une image, gérer les caméras et consulter les alertes ;
- un firmware Arduino pour ESP32-CAM AI Thinker (`plant_disease_esp32`) qui prend des images, exécute le modèle TensorFlow Lite et envoie les résultats vers Firebase Realtime Database ;
- le modèle TFLite de 26 classes utilisé par l’application ; le firmware ESP32 charge séparément `/model.tflite` depuis la carte microSD.

Le fichier `.ino` est le code source du firmware : il est compilé pour la carte ESP32-CAM AI Thinker, puis le firmware compilé est téléversé sur la carte. Le modèle de détection n’est pas compilé dans le firmware actuel : il est lu au démarrage depuis la racine de la carte microSD.

Chaque utilisateur doit créer et configurer son propre projet Firebase.

## Application Flutter

Prérequis : Flutter avec Dart 3.5 ou plus récent (contrainte de `pubspec.yaml`) et la chaîne Android configurée. Vérifiez l’installation avec `flutter doctor`.

1. Créez un projet Firebase et une application Android. Activez Firebase Authentication (fournisseur e-mail/mot de passe) et Realtime Database.
   L’identifiant de package Firebase doit correspondre à `applicationId` dans `plant_disease_app/android/app/build.gradle.kts` (valeur actuelle : `com.example.plant_disease_app`).
2. Depuis la racine du projet, créez le fichier local de configuration. Cette copie n’est pas créée par l’installation de Flutter ni par `flutter pub get` :

   ```powershell
   Copy-Item .\plant_disease_app\firebase_config.example.json .\plant_disease_app\firebase_config.json
   ```

3. Ouvrez `plant_disease_app/firebase_config.json` et remplacez les valeurs `YOUR_…` par celles de votre projet Firebase. Trouvez-les dans Firebase Console → **Paramètres du projet** → **Général** → votre application Android ; l’URL se trouve dans **Realtime Database** :
   - `FIREBASE_API_KEY` : clé API cliente Firebase ;
   - `FIREBASE_APP_ID` : ID de l’application Android Firebase ;
   - `FIREBASE_MESSAGING_SENDER_ID` : numéro du projet Firebase ;
   - `FIREBASE_PROJECT_ID` : ID du projet ;
   - `FIREBASE_DATABASE_URL` : URL de Realtime Database ;
   - `FIREBASE_STORAGE_BUCKET` : bucket indiqué dans les paramètres du projet.
4. Depuis `plant_disease_app`, exécutez `flutter pub get`, puis lancez ou compilez en fournissant le fichier local :

   ```powershell
   flutter run --dart-define-from-file=firebase_config.json
   flutter build apk --dart-define-from-file=firebase_config.json
   ```

`lib/firebase_options.dart` lit ces paramètres à la compilation. Le fichier `google-services.json` et le plugin Gradle Google Services ne sont pas utilisés par cette configuration. Ces paramètres clients seront présents dans l’application compilée ; ils ne doivent pas servir de secrets d’administration.

Le fichier `firebase_config.example.json` est le modèle public à partager. Chacun crée et remplit son propre `firebase_config.json` ; ce fichier ne doit pas être téléversé. Les dépendances Flutter ne le génèrent pas. Le fichier `lib/firebase_options.dart` lit ses valeurs au moment de la compilation.

## Firmware ESP32-CAM

1. Créez le fichier local de configuration depuis la racine du projet :

   ```powershell
   Copy-Item .\plant_disease_esp32\firebase_config.h.example .\plant_disease_esp32\firebase_config.h
   ```

2. Ouvrez `plant_disease_esp32/firebase_config.h` et remplacez les valeurs `YOUR_…` par la clé API cliente, l’URL Realtime Database et les identifiants d’un compte Firebase Authentication de test. L’installation des bibliothèques Arduino ne crée pas ce fichier.
3. Activez le fournisseur e-mail/mot de passe dans Firebase Authentication. Le firmware et l’application doivent utiliser le même compte dans cette version : l’e-mail saisi dans le portail Wi-Fi de l’ESP32, `FIREBASE_USER_EMAIL` et le compte connecté dans l’application doivent correspondre.
4. Configurez les règles Realtime Database dans Firebase Console → **Build** → **Realtime Database** → **Rules**, puis publiez les règles.
5. Copiez `model.tflite` à la racine de la carte microSD. Le firmware lit ce chemin (`/model.tflite`) au démarrage.

Dans Arduino IDE, ouvrez `plant_disease_esp32/plant_disease_esp32.ino` après avoir créé `firebase_config.h` dans le même dossier. Installez la prise en charge des cartes ESP32, sélectionnez **AI Thinker ESP32-CAM** et le schéma de partition **Huge APP (3MB No OTA)**. Installez les bibliothèques Arduino indiquées plus bas. Au premier démarrage, connectez-vous au point d’accès `PlantCam-Setup` pour saisir les identifiants Wi-Fi et l’e-mail du compte de l’application. La carte microSD doit être lisible par l’ESP32 et contenir `model.tflite` à sa racine.

## Fichiers de modèle présents

- `plant_disease_app/assets/models/plantvillage_int8.tflite` est le modèle chargé par l’application Flutter.
- `model.tflite` à la racine est le modèle chargé depuis la carte SD par le firmware ESP32.

## Règles Realtime Database

Les règles déterminent côté serveur qui peut lire ou modifier les données. 

```json
{
  "rules": {
    ".read": "auth != null",
    ".write": "auth != null"
  }
}
```

Pour un prototype réservé à **un seul compte de test**, créez d’abord ce compte, récupérez son UID dans Firebase Console → **Authentication** → **Users**, puis remplacez le marqueur dans les règles suivantes. Elles limitent l’accès à ce compte, mais lui donnent toujours accès à tous les chemins de cette base de test :

```json
{
  "rules": {
    ".read": "auth != null && auth.uid === 'REMPLACER_PAR_UID_DU_COMPTE_DE_TEST'",
    ".write": "auth != null && auth.uid === 'REMPLACER_PAR_UID_DU_COMPTE_DE_TEST'"
  }
}
```

Pour une instance multi-utilisateur, réorganisez les données sous des chemins par UID, adaptez le code Flutter et ESP32, puis écrivez et testez des règles qui vérifient l’UID à chaque chemin. Ne publiez pas une règle globale permissive comme configuration de production.

## Firmware et bibliothèques

Carte : AI Thinker ESP32-CAM. Installez les bibliothèques Arduino [`WiFiManager`](https://github.com/tzapu/WiFiManager) (tzapu), [`Firebase ESP32 Client`](https://github.com/mobizt/Firebase-ESP-Client) (Mobizt, API 4.x), [`Chirale_TensorFlowLite`](https://github.com/spaziochirale/Chirale_TensorFlowLite) et [`ArduinoJson`](https://github.com/bblanchet/ArduinoJson). Le nom `Chirale_TensorFlowLite` correspond à l’en-tête `Chirale_TensorFlowLite.h` inclus par le firmware. La version de Firebase ESP32 Client doit prendre en charge l’authentification par e-mail/mot de passe (`config.api_key` et `auth.user.email/password`). La compatibilité de la bibliothèque TensorFlow Lite avec une carte ESP32-CAM dépend de la version installée et doit être vérifiée lors de la compilation sur le matériel ciblé.
