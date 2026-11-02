// ============================================================
//  main.dart — v4  (Master Plant Disease Dataset, 26 classes)
//
//  Changements vs version précédente :
//    ✓ Classes adaptées au nouveau dataset (format "Plante - Maladie")
//    ✓ extrairePlante() / extraireMaladie() mis à jour (split ' - ')
//    ✓ Correction erreur TfLiteType : on compare avec le dtype
//      du tenseur retourné par getInputTensors() en évitant
//      l'enum TfLiteType.uint8 non disponible dans toutes les
//      versions → on utilise tensor.type.index == 3 (kTfLiteUInt8)
//      OU on inspecte tensor.data.buffer pour détecter uint8
//      → Solution propre : comparer tensor.type avec
//        TfLiteType.kTfLiteUInt8 (nom correct dans tflite_flutter)
//    ✓ Création du dossier assets expliquée en commentaire
//    ✓ Traductions FR mises à jour pour les 26 classes
//    ✓ Badge 📱 pour alertes envoyées depuis le téléphone
//
//  ── SETUP REQUIS ──────────────────────────────────────────
//  1. Créer le dossier assets/models/ à la racine du projet
//     (même niveau que lib/, pubspec.yaml) :
//       mkdir -p assets/models
//     Copier le modèle :
//       cp plantvillage_int8.tflite assets/models/
//
//  2. Dans pubspec.yaml, ajouter sous la clé flutter: :
//       flutter:
//         assets:
//           - assets/models/plantvillage_int8.tflite
//
//  3. Dépendances à ajouter dans pubspec.yaml :
//       tflite_flutter: ^0.10.4
//       image_picker: ^1.1.2
//       image: ^4.1.7
//
//  4. Android : dans android/app/src/main/AndroidManifest.xml
//     ajouter dans <manifest> :
//       <uses-permission android:name="android.permission.CAMERA"/>
//       <uses-permission
//         android:name="android.permission.READ_EXTERNAL_STORAGE"/>
//
//  5. Dans android/app/build.gradle, ajouter dans android{} :
//       aaptOptions {
//         noCompress "tflite"
//       }
// ============================================================

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'auth/login_screen.dart';
import 'auth/register_screen.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'firebase_options.dart';

// ============================================================
//  26 CLASSES — Master Plant Disease Dataset
//  Ordre exact de train_generator.class_indices (alphabétique)
// ============================================================
const List<String> TOUTES_LES_CLASSES = [
  "Apple - Healthy",                      //  0
  "Apple - Rust",                         //  1
  "Apple - apple black rot",              //  2
  "Apple - apple scab",                   //  3
  "Blueberry - Healthy",                  //  4
  "Grape - Black Rot",                    //  5
  "Grape - Healthy",                      //  6
  "Peach - Healthy",                      //  7
  "Potato - Early Blight",               //  8
  "Potato - Healthy",                     //  9
  "Potato - Late Blight",                // 10
  "Raspberry - Healthy",                 // 11
  "Soybean - Healthy",                   // 12
  "Squash - Powdery Mildew",             // 13
  "Strawberry - Healthy",                // 14
  "Strawberry - strawberry leaf scorch", // 15
  "Tomato - Bacterial Spot",             // 16
  "Tomato - Early Blight",               // 17
  "Tomato - Healthy",                    // 18
  "Tomato - Late Blight",                // 19
  "Tomato - Leaf Mold",                  // 20
  "Tomato - Mosaic Virus",               // 21
  "Tomato - Septoria Leaf Spot",         // 22
  "Tomato - Spider Mites",               // 23
  "Tomato - Target Spot",                // 24
  "Tomato - Yellow Leaf Curl Virus",     // 25
];

// ── Parsing "Plante - Maladie" ────────────────────────────
String extrairePlante(String classe) => classe.split(' - ').first;

String extraireMaladie(String classe) {
  final parts = classe.split(' - ');
  return parts.length > 1 ? parts.sublist(1).join(' - ') : classe;
}

bool estSaine(String classe) =>
    extraireMaladie(classe).toLowerCase().contains('healthy');

// ── Liste unique des plantes pour la config caméra ────────
final List<String> PLANTES_DISPONIBLES = TOUTES_LES_CLASSES
    .map(extrairePlante)
    .toSet()
    .toList()
  ..sort();

// ============================================================
//  TRADUCTIONS FRANÇAISES — adaptées aux 26 classes
// ============================================================
const Map<String, String> TRADUCTION_PLANTES = {
  "Apple":      "Pommier",
  "Blueberry":  "Myrtille",
  "Grape":      "Vigne",
  "Peach":      "Pêcher",
  "Potato":     "Pomme de terre",
  "Raspberry":  "Framboisier",
  "Soybean":    "Soja",
  "Squash":     "Courge",
  "Strawberry": "Fraisier",
  "Tomato":     "Tomate",
};

String traduirePlante(String p) => TRADUCTION_PLANTES[p] ?? p;

const Map<String, String> TRADUCTION_MALADIES = {
  "Healthy":                    "Saine",
  "healthy":                    "Saine",
  "Rust":                       "Rouille",
  "apple black rot":            "Pourriture noire",
  "apple scab":                 "Tavelure",
  "Black Rot":                  "Pourriture noire",
  "Early Blight":               "Alternariose précoce",
  "Late Blight":                "Mildiou tardif",
  "Powdery Mildew":             "Oïdium",
  "strawberry leaf scorch":     "Brûlure des feuilles",
  "Bacterial Spot":             "Tache bactérienne",
  "Leaf Mold":                  "Moisissure des feuilles",
  "Mosaic Virus":               "Virus de la mosaïque",
  "Septoria Leaf Spot":         "Septoriose",
  "Spider Mites":               "Acariens",
  "Target Spot":                "Tache cible",
  "Yellow Leaf Curl Virus":     "Virus des feuilles jaunes",
};

String traduireMaladie(String m) => TRADUCTION_MALADIES[m] ?? m;

// ============================================================
//  TRAITEMENTS
// ============================================================
const Map<String, String> TRAITEMENTS = {
  "scab":           "Appliquer fongicide captane ou myclobutanil.",
  "black rot":      "Retirer les parties affectées, appliquer fongicide cuivrique.",
  "rust":           "Appliquer fongicide triazole, améliorer la ventilation.",
  "powdery mildew": "Appliquer soufre micronisé ou fongicide systémique.",
  "blight":         "Appliquer mancozèbe ou chlorothalonil, rotation des cultures.",
  "spot":           "Retirer feuilles infectées, appliquer fongicide cuivrique.",
  "mosaic virus":   "Aucun traitement curatif — retirer et détruire les plants infectés.",
  "yellow leaf curl":"Aucun traitement curatif — lutter contre insectes vecteurs.",
  "spider mites":   "Appliquer acaricide, augmenter l'humidité ambiante.",
  "leaf scorch":    "Améliorer l'irrigation, apporter du potassium.",
  "leaf mold":      "Améliorer la ventilation, appliquer fongicide cuivrique.",
  "healthy":        "Aucun traitement nécessaire.",
};

String obtenirTraitement(String classe) {
  final maladie = extraireMaladie(classe).toLowerCase();
  for (final e in TRAITEMENTS.entries) {
    if (maladie.contains(e.key)) return e.value;
  }
  return "Consulter un spécialiste agricole pour ce cas.";
}

// ============================================================
//  CONSTANTES
// ============================================================
const int    MIN_ALERTES_PAR_JOUR   = 2;    // alertes minimum attendues par caméra/jour
const double SEUIL_CONFIANCE        = 0.75;
const String MODEL_ASSET = 'assets/models/plantvillage_int8.tflite';

// ============================================================
//  NOTIFICATIONS
// ============================================================
final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> initNotifications() async {
  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  await notificationsPlugin.initialize(
      const InitializationSettings(android: androidSettings));
  const channel = AndroidNotificationChannel(
    'alertes_maladies', 'Alertes Maladies des Plantes',
    description: 'Notifications de détection de maladies',
    importance: Importance.high,
  );
  await notificationsPlugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
  await notificationsPlugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

Future<void> afficherNotification(String titre, String message) async {
  await notificationsPlugin.show(
    DateTime.now().millisecondsSinceEpoch ~/ 1000,
    titre, message,
    NotificationDetails(
      android: AndroidNotificationDetails(
        'alertes_maladies', 'Alertes Maladies des Plantes',
        importance: Importance.high, priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    ),
  );
}

// ============================================================
//  POINT D'ENTRÉE
// ============================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await initNotifications();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Détection Maladies Plantes',
      theme: ThemeData(primarySwatch: Colors.green, useMaterial3: true),
      home: const AuthWrapper(),
      routes: {
        '/login':    (_) => const LoginScreen(),
        '/register': (_) => const RegisterScreen(),
      },
    );
  }
}

// ============================================================
//  AUTH WRAPPER — redirige selon état de connexion
//  StreamBuilder écoute FirebaseAuth.authStateChanges() :
//    - utilisateur connecté  → CamerasScreen (app principale)
//    - non connecté          → LoginScreen
//  La redirection est automatique à la connexion/déconnexion.
// ============================================================
class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: Colors.green),
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return const CamerasScreen();
        }
        return const LoginScreen();
      },
    );
  }
}

// ============================================================
//  MODÈLE — Camera
// ============================================================
class Camera {
  final String id;
  final String? nom;
  final List<String> plantes;
  final bool configuree;
  final int lastSeen;
  final String proprietaire;

  Camera({
    required this.id,
    required this.nom,
    required this.plantes,
    required this.configuree,
    required this.lastSeen,
    required this.proprietaire,
  });

  factory Camera.fromMap(String id, Map<String, dynamic> map) => Camera(
        id: id,
        nom: map['nom'],
        plantes: List<String>.from(map['plantes'] ?? []),
        configuree: map['configuree'] == true,
        lastSeen: map['last_seen'] ?? 0,
        proprietaire: map['proprietaire'] ?? '',
      );

  bool get estSuspecte {
    if (!configuree) return false;       // pas encore configurée, pas concernée
    if (lastSeen == 0) return true;      // jamais connectée depuis l'enregistrement
    final maintenant = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final ecoule = maintenant - lastSeen;
    return ecoule > 24 * 3600;           // 24h en secondes
  }

  String get dernierEnvoiTexte {
    if (lastSeen == 0) return 'Jamais connectée';
    final ecoul = (DateTime.now().millisecondsSinceEpoch ~/ 1000) - lastSeen;
    if (ecoul < 60)    return 'Il y a moins d\'une minute';
    if (ecoul < 3600)  return 'Il y a ${ecoul ~/ 60} min';
    if (ecoul < 86400) return 'Il y a ${ecoul ~/ 3600}h${(ecoul % 3600) ~/ 60}min';
    return 'Il y a ${ecoul ~/ 86400} jour(s)';
  }
}

// ============================================================
//  ÉCRAN RACINE — 3 onglets
// ============================================================
class CamerasScreen extends StatefulWidget {
  const CamerasScreen({super.key});
  @override
  State<CamerasScreen> createState() => _CamerasScreenState();
}

class _CamerasScreenState extends State<CamerasScreen> {
  int _ongletActif = 0;
  Set<String> _alertesVues = {};
  Set<String> _camerasDejaNotifiees = {};

  @override
  void initState() {
    super.initState();
    _chargerPrefs();
    _ecouterAlertes();
    _ecouterCameras();
  }
  
  void _ecouterCameras() {
  FirebaseDatabase.instance.ref('cameras').onValue.listen((event) {
    if (event.snapshot.value == null) return;
    final data = Map<String, dynamic>.from(event.snapshot.value as Map);
    final cameras = data.entries
        .map((e) => Camera.fromMap(e.key, Map<String, dynamic>.from(e.value as Map)))
        .toList();
    _verifierEtNotifier(cameras);
  });
}

void _verifierEtNotifier(List<Camera> cameras) {
  bool changement = false;
  for (final cam in cameras) {
    if (cam.estSuspecte && !_camerasDejaNotifiees.contains(cam.id)) {
      _camerasDejaNotifiees.add(cam.id);
      changement = true;
      afficherNotification(
        '⚠️ Caméra suspecte',
        '${cam.nom ?? cam.id} n\'a pas envoyé depuis ${cam.dernierEnvoiTexte.toLowerCase()}',
      );
    } else if (!cam.estSuspecte && _camerasDejaNotifiees.contains(cam.id)) {
      _camerasDejaNotifiees.remove(cam.id);
      changement = true;
    }
  }
  if (changement) _sauvegarderPrefs();
}

  Future<void> _chargerPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _alertesVues = (prefs.getStringList('alertes_vues') ?? []).toSet();
      _camerasDejaNotifiees = (prefs.getStringList('cameras_notifiees') ?? []).toSet();
    });
  }

  Future<void> _sauvegarderPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('alertes_vues', _alertesVues.toList());
    await prefs.setStringList('cameras_notifiees', _camerasDejaNotifiees.toList());
  }

  void _ecouterAlertes() {
    FirebaseDatabase.instance.ref('alertes').onValue.listen((event) {
      if (event.snapshot.value == null) return;
      final data = Map<String, dynamic>.from(event.snapshot.value as Map);
      data.forEach((camId, alertesMap) {
        Map<String, dynamic>.from(alertesMap as Map).forEach((alerteId, v) {
          final alerte = Map<String, dynamic>.from(v as Map);
          final cle = '$camId-$alerteId';
          if (!_alertesVues.contains(cle)) {
            _alertesVues.add(cle);
            _sauvegarderPrefs();
            if (alerte['alerte'] == true) {
              afficherNotification(
                '🔴 Maladie détectée',
                '${alerte['maladie']} — ${(alerte['confiance'] ?? 0).toStringAsFixed(0)}%',
              );
            }
          }
        });
      });
    });
  }



  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🌿 Détection Maladies Plantes'),
        backgroundColor: Colors.green,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white),
            tooltip: 'Se déconnecter',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              // AuthWrapper redirige automatiquement vers LoginScreen
            },
          ),
        ],
      ),
      body: [
        const ToutesLesAlertesScreen(),
        const ListeCamerasScreen(),
        const AnalyserPhotoScreen(),
      ][_ongletActif],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _ongletActif,
        selectedItemColor: Colors.green,
        onTap: (i) => setState(() => _ongletActif = i),
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.notifications), label: 'Alertes'),
          const BottomNavigationBarItem(icon: Icon(Icons.camera_alt),    label: 'Mes caméras'),
          const BottomNavigationBarItem(icon: Icon(Icons.search),        label: 'Analyser'),
        ],
      ),
    );
  }
}

// ============================================================
//  ÉCRAN — Analyser une photo (inférence locale)
// ============================================================
class AnalyserPhotoScreen extends StatefulWidget {
  const AnalyserPhotoScreen({super.key});
  @override
  State<AnalyserPhotoScreen> createState() => _AnalyserPhotoScreenState();
}

class _AnalyserPhotoScreenState extends State<AnalyserPhotoScreen> {
  File?   _imageSelectionnee;
  bool    _chargementModele = false;
  bool    _inference        = false;
  String? _classeResultat;
  double? _confianceResultat;
  String? _erreur;
  bool    _envoiEnCours = false;
  bool    _envoiReussi  = false;

  Interpreter? _interpreter;
  final ImagePicker _picker = ImagePicker();

  @override
  void dispose() {
    _interpreter?.close();
    super.dispose();
  }

  // ── Chargement lazy du modèle ─────────────────────────────
  // ── Sélection d'image (appareil photo ou galerie) ──────
  Future<void> _selectionner(ImageSource source) async {
    setState(() {
      _classeResultat    = null;
      _confianceResultat = null;
      _erreur            = null;
      _envoiReussi       = false;
    });
    final XFile? picked = await _picker.pickImage(
      source: source, imageQuality: 90, maxWidth: 1024,
    );
    if (picked == null) return;
    setState(() { _imageSelectionnee = File(picked.path); });
    await _lancerInference();
  }

  // ── Chargement du modèle (lazy) — tflite_plus ───────────
  Future<Interpreter> _getInterpreter() async {
    if (_interpreter != null) return _interpreter!;
    setState(() { _chargementModele = true; _erreur = null; });
    try {
      _interpreter = await Interpreter.fromAsset(MODEL_ASSET);
      return _interpreter!;
    } finally {
      if (mounted) setState(() { _chargementModele = false; });
    }
  }

  // ── Inférence TFLite avec tflite_plus ────────────────────
  //  tflite_plus accepte des TypedData directement :
  //    - Uint8List pour modèle INT8 quantisé  (index type == 3)
  //    - Float32List pour modèle float32       (index type == 1)
  //  Plus de listes imbriquées → compatible Flutter 3.44+
  Future<void> _lancerInference() async {
    if (_imageSelectionnee == null) return;
    setState(() { _inference = true; _erreur = null; });
    try {
      final interp       = await _getInterpreter();
      final inputTensor  = interp.getInputTensors().first;
      final outputTensor = interp.getOutputTensors().first;
      final isUint8In    = inputTensor.type.index == 3;
      final isInt8In     = inputTensor.type.index == 9;
      final isUint8Out   = outputTensor.type.index == 3;
      final isInt8Out    = outputTensor.type.index == 9;

      // Décoder + redimensionner à 224×224
      final bytes   = await _imageSelectionnee!.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) throw Exception('Impossible de décoder l\'image.');
      final resized = img.copyResize(decoded, width: 224, height: 224);

      if (isInt8In) {
        // ── Modèle INT8 signé : même prétraitement que le .ino ─────
        //  Keras : preprocess_input → (pixel/127.5) - 1.0 → [-1, +1]
        //  Puis quantisation : int8 = float32/scale + zero_point
        final scaleIn = inputTensor.params.scale;
        final zpIn    = inputTensor.params.zeroPoint;

        final inputBuf = Int8List(224 * 224 * 3);
        int off = 0;
        for (int y = 0; y < 224; y++) {
          for (int x = 0; x < 224; x++) {
            final p = resized.getPixel(x, y);
            for (final channel in [p.r, p.g, p.b]) {
              final pixelNorm = (channel.toDouble() / 127.5) - 1.0;
              int val = (pixelNorm / scaleIn + zpIn).round();
              inputBuf[off++] = val.clamp(-128, 127);
            }
          }
        }

        if (isInt8Out) {
          final outBuf    = Int8List(TOUTES_LES_CLASSES.length);
          interp.run(inputBuf.buffer, outBuf.buffer);
          final scaleOut = outputTensor.params.scale;
          final zpOut    = outputTensor.params.zeroPoint;
          _extraireResultat(outBuf.map((v) => (v - zpOut) * scaleOut).toList());
        } else {
          final outBuf = Float32List(TOUTES_LES_CLASSES.length);
          interp.run(inputBuf.buffer, outBuf.buffer);
          _extraireResultat(outBuf.toList());
        }
      } else if (isUint8In) {
        // ── Modèle UINT8 non signé : pixels bruts [0, 255] ──────────
        final inputBuf = Uint8List(224 * 224 * 3);
        int off = 0;
        for (int y = 0; y < 224; y++) {
          for (int x = 0; x < 224; x++) {
            final p = resized.getPixel(x, y);
            inputBuf[off++] = p.r.toInt().clamp(0, 255);
            inputBuf[off++] = p.g.toInt().clamp(0, 255);
            inputBuf[off++] = p.b.toInt().clamp(0, 255);
          }
        }
        if (isUint8Out) {
          final outBuf    = Uint8List(TOUTES_LES_CLASSES.length);
          interp.run(inputBuf.buffer, outBuf.buffer);
          final scale     = outputTensor.params.scale;
          final zeroPoint = outputTensor.params.zeroPoint;
          _extraireResultat(outBuf.map((v) => (v - zeroPoint) * scale).toList());
        } else {
          final outBuf = Float32List(TOUTES_LES_CLASSES.length);
          interp.run(inputBuf.buffer, outBuf.buffer);
          _extraireResultat(outBuf.toList());
        }
      } else {
        // ── Modèle float32 : normaliser [-1, 1] ─────────────────────
        final inputBuf = Float32List(224 * 224 * 3);
        int off = 0;
        for (int y = 0; y < 224; y++) {
          for (int x = 0; x < 224; x++) {
            final p = resized.getPixel(x, y);
            inputBuf[off++] = p.r / 127.5 - 1.0;
            inputBuf[off++] = p.g / 127.5 - 1.0;
            inputBuf[off++] = p.b / 127.5 - 1.0;
          }
        }
        final outBuf = Float32List(TOUTES_LES_CLASSES.length);
        interp.run(inputBuf.buffer, outBuf.buffer);
        _extraireResultat(outBuf.toList());
      }
    } catch (e) {
      setState(() { _erreur = e.toString(); });
    } finally {
      if (mounted) setState(() { _inference = false; });
    }
  }

  // ── Trouver la classe avec le score le plus élevé ────────
  void _extraireResultat(List<double> scores) {
    double maxScore = -1;
    int    maxIdx   = 0;
    for (int i = 0; i < scores.length; i++) {
      if (scores[i] > maxScore) { maxScore = scores[i]; maxIdx = i; }
    }
    setState(() {
      _classeResultat    = TOUTES_LES_CLASSES[maxIdx];
      _confianceResultat = maxScore;
    });
  }

  // ── Envoi vers Firebase ───────────────────────────────────
  Future<void> _envoyerVersFirebase(String cameraId) async {
    if (_classeResultat == null || _confianceResultat == null) return;
    setState(() { _envoiEnCours = true; _envoiReussi = false; });
    try {
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sain = estSaine(_classeResultat!);
      await FirebaseDatabase.instance.ref('alertes/$cameraId').push().set({
        'maladie':    _classeResultat,
        'confiance':  double.parse((_confianceResultat! * 100).toStringAsFixed(1)),
        'traitement': obtenirTraitement(_classeResultat!),
        'timestamp':  ts,
        'alerte':     !sain && _confianceResultat! >= SEUIL_CONFIANCE,
        'source':     'telephone',
      });
      await FirebaseDatabase.instance.ref('cameras/$cameraId').update({'last_seen': ts});
      setState(() { _envoiReussi = true; });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erreur : $e')));
    } finally {
      if (mounted) setState(() { _envoiEnCours = false; });
    }
  }

  // ── Dialogue choix de caméra ──────────────────────────────
  Future<void> _choisirCamera() async {
    final snap = await FirebaseDatabase.instance.ref('cameras').get();
    if (!snap.exists || snap.value == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aucune caméra configurée.')));
      return;
    }
    final cameras = Map<String, dynamic>.from(snap.value as Map)
        .entries
        .map((e) => Camera.fromMap(e.key, Map<String, dynamic>.from(e.value as Map)))
        .where((c) => c.configuree)
        .toList();

    if (!mounted) return;
    final choix = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Envoyer vers la caméra'),
        children: cameras
            .map((c) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, c.id),
                  child: Text(c.nom ?? c.id),
                ))
            .toList(),
      ),
    );
    if (choix != null) await _envoyerVersFirebase(choix);
  }

  // ── UI ────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final bool sain = _classeResultat != null && estSaine(_classeResultat!);
    final Color couleurResultat = _classeResultat == null
        ? Colors.grey.shade100
        : sain ? Colors.green.shade50 : Colors.red.shade50;

    return Scaffold(
      appBar: AppBar(
          title: const Text('📸 Analyser une photo'),
          backgroundColor: Colors.green),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [

          // Instructions
          const Text(
            'Prenez une photo d\'une feuille ou choisissez-en une '
            'depuis la galerie. L\'analyse est effectuée directement '
            'sur le téléphone, sans connexion Internet.',
            style: TextStyle(color: Colors.black54, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),

          // Boutons source
          Row(children: [
            Expanded(child: ElevatedButton.icon(
              onPressed: _inference ? null : () => _selectionner(ImageSource.camera),
              icon: const Icon(Icons.camera_alt),
              label: const Text('Appareil photo'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            )),
            const SizedBox(width: 12),
            Expanded(child: ElevatedButton.icon(
              onPressed: _inference ? null : () => _selectionner(ImageSource.gallery),
              icon: const Icon(Icons.photo_library),
              label: const Text('Galerie'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            )),
          ]),
          const SizedBox(height: 20),

          // Aperçu image
          if (_imageSelectionnee != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(_imageSelectionnee!, height: 220, fit: BoxFit.cover),
            ),
            const SizedBox(height: 16),
          ],

          // Indicateur chargement modèle
          if (_chargementModele)
            const _LoadingRow(message: 'Chargement du modèle…'),

          // Indicateur inférence
          if (_inference && !_chargementModele)
            const _LoadingRow(message: 'Analyse en cours…'),

          // Erreur
          if (_erreur != null)
            Card(
              color: Colors.red.shade50,
              child: Padding(padding: const EdgeInsets.all(12),
                  child: Text(_erreur!, style: const TextStyle(color: Colors.red))),
            ),

          // Résultat
          if (_classeResultat != null && _confianceResultat != null) ...[
            Card(
              color: couleurResultat,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

                  // Titre
                  Row(children: [
                    Icon(sain ? Icons.check_circle : Icons.warning_amber_rounded,
                        color: sain ? Colors.green : Colors.red, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(
                      '${traduirePlante(extrairePlante(_classeResultat!))} — '
                      '${traduireMaladie(extraireMaladie(_classeResultat!))}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    )),
                  ]),
                  const SizedBox(height: 12),

                  // Barre de confiance
                  Text('Confiance : ${(_confianceResultat! * 100).toStringAsFixed(1)}%',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _confianceResultat,
                      minHeight: 8,
                      backgroundColor: Colors.grey.shade200,
                      color: _confianceResultat! >= SEUIL_CONFIANCE
                          ? (sain ? Colors.green : Colors.red)
                          : Colors.orange,
                    ),
                  ),
                  if (_confianceResultat! < SEUIL_CONFIANCE)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('⚠️ Confiance faible — résultat peu fiable',
                          style: TextStyle(
                              color: Colors.orange, fontSize: 12,
                              fontStyle: FontStyle.italic)),
                    ),
                  const SizedBox(height: 12),

                  // Traitement
                  if (!sain) ...[
                    const Text('Traitement recommandé :',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(obtenirTraitement(_classeResultat!),
                        style: TextStyle(fontSize: 13, color: Colors.green.shade700)),
                    const SizedBox(height: 12),
                  ],

                  // Classe brute
                  Text('Classe : $_classeResultat',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ]),
              ),
            ),
            const SizedBox(height: 12),

            // Bouton envoi Firebase
            if (_envoiReussi)
              const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.cloud_done, color: Colors.green),
                SizedBox(width: 8),
                Text('Envoyé vers Firebase ✅',
                    style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600)),
              ])
            else
              OutlinedButton.icon(
                onPressed: _envoiEnCours ? null : _choisirCamera,
                icon: _envoiEnCours
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.cloud_upload),
                label: Text(_envoiEnCours ? 'Envoi en cours…' : 'Envoyer vers Firebase'),
                style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.green.shade700,
                    side: BorderSide(color: Colors.green.shade700),
                    padding: const EdgeInsets.symmetric(vertical: 12)),
              ),
          ],

          // Placeholder
          if (_imageSelectionnee == null && !_inference)
            Container(
              height: 180,
              decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300)),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.photo_camera, size: 48, color: Colors.grey),
                  SizedBox(height: 8),
                  Text('Aucune image sélectionnée',
                      style: TextStyle(color: Colors.grey)),
                ],
              ),
            ),
        ]),
      ),
    );
  }
}

// Widget utilitaire — indicateur de chargement
class _LoadingRow extends StatelessWidget {
  final String message;
  const _LoadingRow({required this.message});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      const SizedBox(width: 20, height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.green)),
      const SizedBox(width: 10),
      Text(message, style: const TextStyle(color: Colors.black54)),
    ]),
  );
}

// ============================================================
//  ÉCRAN — Toutes les alertes
// ============================================================
// ============================================================
//  ÉCRAN — Toutes les alertes
// ============================================================
class ToutesLesAlertesScreen extends StatefulWidget {
  const ToutesLesAlertesScreen({super.key});
  @override
  State<ToutesLesAlertesScreen> createState() => _ToutesLesAlertesScreenState();
}

class _ToutesLesAlertesScreenState extends State<ToutesLesAlertesScreen> {
  bool _afficherArchivees = false;

  Future<void> _archiverAlerte(String camId, String alerteId) async {
    await FirebaseDatabase.instance
        .ref('alertes/$camId/$alerteId')
        .update({'archivee': true});
  }

  String _formaterDate(int ts) =>
      DateFormat('dd/MM/yyyy à HH:mm')
          .format(DateTime.fromMillisecondsSinceEpoch(ts * 1000));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_afficherArchivees ? 'Archives' : 'Alertes'),
        backgroundColor: Colors.green,
        actions: [
          IconButton(
            icon: Icon(_afficherArchivees ? Icons.inbox : Icons.archive_outlined,
                color: Colors.white),
            tooltip: _afficherArchivees ? 'Voir les alertes actives' : 'Voir les archives',
            onPressed: () => setState(() => _afficherArchivees = !_afficherArchivees),
          ),
        ],
      ),
      body: StreamBuilder(
        stream: FirebaseDatabase.instance.ref('cameras').onValue,
        builder: (context, AsyncSnapshot<DatabaseEvent> camSnap) {
          final Map<String, Camera> cameras = {};
          if (camSnap.hasData && camSnap.data!.snapshot.value != null) {
            Map<String, dynamic>.from(camSnap.data!.snapshot.value as Map)
                .forEach((id, v) => cameras[id] =
                    Camera.fromMap(id, Map<String, dynamic>.from(v as Map)));
          }
          final String currentEmail = FirebaseAuth.instance.currentUser?.email ?? '';
          cameras.removeWhere((id, c) => c.proprietaire != currentEmail);

          final camerasNonConfig =
              cameras.values.where((c) => !c.configuree).toList();

          return StreamBuilder(
            stream: FirebaseDatabase.instance.ref('alertes').onValue,
            builder: (context, AsyncSnapshot<DatabaseEvent> alSnap) {
              final List<Map<String, dynamic>> toutesAlertes = [];
              if (alSnap.hasData && alSnap.data!.snapshot.value != null) {
                Map<String, dynamic>.from(alSnap.data!.snapshot.value as Map)
                    .forEach((camId, alertesMap) {
                  if (!cameras.containsKey(camId)) return;
                  Map<String, dynamic>.from(alertesMap as Map)
                      .forEach((alerteId, v) {
                    final a = Map<String, dynamic>.from(v as Map);
                    a['_cameraId']  = camId;
                    a['_cameraNom'] = cameras[camId]?.nom ?? camId;
                    a['_alerteId']  = alerteId;
                    final bool archivee = a['archivee'] == true;
                    if (archivee == _afficherArchivees) {
                      toutesAlertes.add(a);
                    }
                  });
                });
              }
              toutesAlertes.sort((a, b) =>
                  (b['timestamp'] ?? 0).compareTo(a['timestamp'] ?? 0));

              return ListView(children: [
                // Bannières non configurées (seulement en vue "actives")
                if (!_afficherArchivees)
                  ...camerasNonConfig.map((cam) => Card(
                        margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                        color: Colors.amber.shade100,
                        child: ListTile(
                          leading: const Icon(Icons.warning_amber_rounded,
                              color: Colors.orange, size: 32),
                          title: Text('Nouvelle caméra (${cam.id})',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'Touchez pour la nommer et choisir ses plantes'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(context, MaterialPageRoute(
                              builder: (_) => ConfigurerCameraScreen(camera: cam))),
                        ),
                      )),

                if (toutesAlertes.isEmpty && (camerasNonConfig.isEmpty || _afficherArchivees))
                  Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(child: Text(_afficherArchivees
                          ? 'Aucune alerte archivée.'
                          : 'Aucune alerte pour le moment.'))),

                ...toutesAlertes.map((a) {
                  final String classe    = a['maladie'] ?? 'inconnu';
                  final String plante    = extrairePlante(classe);
                  final String maladie   = extraireMaladie(classe);
                  final double confiance = (a['confiance'] ?? 0).toDouble();
                  final String traitement= a['traitement'] ?? 'Aucun';
                  final int    ts        = a['timestamp'] ?? 0;
                  final bool   sain      = estSaine(classe);
                  final String camNom    = a['_cameraNom'];
                  final bool   phone     = a['source'] == 'telephone';
                  final String camId     = a['_cameraId'];
                  final String alerteId  = a['_alerteId'];
                  final camActuelle      = cameras[camId];
                  final bool   coherent  = camActuelle == null
                      ? true
                      : camActuelle.plantes.contains(plante);

                  return Dismissible(
                    key: Key('$camId-$alerteId'),
                    direction: _afficherArchivees
                        ? DismissDirection.none
                        : DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.archive, color: Colors.white),
                    ),
                    onDismissed: (_) => _archiverAlerte(camId, alerteId),
                    child: Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      color: !coherent
                          ? Colors.orange.shade50
                          : sain ? Colors.green.shade50 : Colors.red.shade50,
                      child: ListTile(
                        leading: Icon(
                          !coherent ? Icons.help_outline
                              : sain ? Icons.check_circle
                                     : Icons.warning_amber_rounded,
                          color: !coherent ? Colors.orange
                              : sain ? Colors.green : Colors.red,
                          size: 36),
                        title: Row(children: [
                          Expanded(child: Text(
                            '${traduirePlante(plante)} — ${traduireMaladie(maladie)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          )),
                          if (phone) _BadgeTelephone(),
                        ]),
                        subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('📷 $camNom',
                              style: TextStyle(color: Colors.green.shade700,
                                  fontWeight: FontWeight.w600, fontSize: 12)),
                          Text(_formaterDate(ts),
                              style: TextStyle(
                                  color: Colors.grey.shade600, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text('Confiance : ${confiance.toStringAsFixed(1)}%'),
                          Text('Traitement : $traitement',
    style: TextStyle(color: Colors.green.shade700)),
                          if (!coherent)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                '⚠️ Incohérence — vérifiez la config de cette caméra',
                                style: TextStyle(color: Colors.orange,
                                    fontStyle: FontStyle.italic, fontSize: 12),
                              ),
                            ),
                        ]),
                        isThreeLine: true,
                      ),
                    ),
                  );
                }),
              ]);
            },
          );
        },
      ),
    );
  }
}
// ============================================================
//  ÉCRAN — Liste des caméras
// ============================================================
class ListeCamerasScreen extends StatelessWidget {
  const ListeCamerasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(

      body: StreamBuilder(
        stream: FirebaseDatabase.instance.ref('cameras').onValue,
        builder: (context, AsyncSnapshot<DatabaseEvent> snap) {
          if (snap.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (!snap.hasData || snap.data!.snapshot.value == null)
            return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Aucune caméra détectée.\n\nAllumez votre ESP32-CAM — '
                    'elle apparaîtra ici automatiquement dès sa première connexion.',
                    textAlign: TextAlign.center,
                  ),
                ));

          final String currentEmail = FirebaseAuth.instance.currentUser?.email ?? '';

          final cameras = Map<String, dynamic>.from(snap.data!.snapshot.value as Map)
              .entries
              .map((e) => Camera.fromMap(e.key, Map<String, dynamic>.from(e.value as Map)))
              .where((c) => c.proprietaire == currentEmail) 
              .toList();

          return ListView.builder(
            itemCount: cameras.length,
            itemBuilder: (context, i) {
              final cam = cameras[i];
              final Color couleurCarte = !cam.configuree
                  ? Colors.amber.shade50
                  : cam.estSuspecte ? Colors.red.shade50 : Colors.white;
              final Color couleurIcone = !cam.configuree
                  ? Colors.orange
                  : cam.estSuspecte ? Colors.red : Colors.green;

              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                color: couleurCarte,
                child: ListTile(
                  leading: Stack(clipBehavior: Clip.none, children: [
                    Icon(Icons.camera_alt, color: couleurIcone, size: 32),
                    if (cam.estSuspecte)
                      Positioned(
                        right: -6, top: -6,
                        child: Container(
                          width: 16, height: 16,
                          decoration: const BoxDecoration(
                              color: Colors.red, shape: BoxShape.circle),
                          child: const Icon(Icons.warning,
                              size: 11, color: Colors.white),
                        ),
                      ),
                  ]),
                  title: Row(children: [
                    Expanded(child: Text(
                      cam.nom ?? '${cam.id} (non configurée)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    )),
                    if (cam.configuree)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: cam.estSuspecte
                              ? Colors.red.shade100 : Colors.green.shade100,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          cam.estSuspecte ? 'Hors ligne' : 'Active',
                          style: TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600,
                              color: cam.estSuspecte
                                  ? Colors.red.shade700 : Colors.green.shade700),
                        ),
                      ),
                  ]),
                  subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    if (cam.configuree)
                      Text('Plantes : ${cam.plantes.map(traduirePlante).join(", ")}',
                          style: const TextStyle(fontSize: 12)),
                    if (cam.configuree)
                      Text(
                        cam.estSuspecte
                            ? '⚠️ Silencieuse — ${cam.dernierEnvoiTexte}'
                            : '✅ Dernier envoi : ${cam.dernierEnvoiTexte}',
                        style: TextStyle(
                            fontSize: 12,
                            color: cam.estSuspecte
                                ? Colors.red.shade700 : Colors.green.shade700,
                            fontWeight: cam.estSuspecte
                                ? FontWeight.w600 : FontWeight.normal),
                      ),
                    if (!cam.configuree)
                      const Text('Touchez pour configurer cette caméra',
                          style: TextStyle(fontSize: 12)),
                  ]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => cam.configuree
                          ? AlertesCameraScreen(camera: cam)
                          : ConfigurerCameraScreen(camera: cam))),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================
//  ÉCRAN — Configurer une caméra
// ============================================================
class ConfigurerCameraScreen extends StatefulWidget {
  final Camera camera;
  const ConfigurerCameraScreen({super.key, required this.camera});
  @override
  State<ConfigurerCameraScreen> createState() => _ConfigurerCameraScreenState();
}

class _ConfigurerCameraScreenState extends State<ConfigurerCameraScreen> {
  final TextEditingController _nomCtrl = TextEditingController();
  final Set<String> _plantes = {};

  Future<void> _sauvegarder() async {
    if (_nomCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Donne un nom à la caméra.')));
      return;
    }
    if (_plantes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sélectionne au moins une plante.')));
      return;
    }
    await FirebaseDatabase.instance.ref('cameras/${widget.camera.id}').update({
      'nom': _nomCtrl.text.trim(),
      'plantes': _plantes.toList(),
      'configuree': true,
    });
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text('Configurer ${widget.camera.id}'),
          backgroundColor: Colors.green),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Nom de la caméra / zone',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _nomCtrl,
            decoration: const InputDecoration(
                hintText: 'ex: Serre Nord, Zone tomates...',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 24),
          const Text('Plantes surveillées',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: PLANTES_DISPONIBLES
                  .map((p) => CheckboxListTile(
                        title: Text(traduirePlante(p)),
                        value: _plantes.contains(p),
                        activeColor: Colors.green,
                        onChanged: (v) => setState(() =>
                            v! ? _plantes.add(p) : _plantes.remove(p)),
                      ))
                  .toList(),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _sauvegarder,
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              child: const Text('Enregistrer',
                  style: TextStyle(color: Colors.white)),
            ),
          ),
        ]),
      ),
    );
  }
}

// ============================================================
//  ÉCRAN — Alertes d'une caméra spécifique
// ============================================================
// ============================================================
//  ÉCRAN — Alertes d'une caméra spécifique
// ============================================================
class AlertesCameraScreen extends StatefulWidget {
  final Camera camera;
  const AlertesCameraScreen({super.key, required this.camera});
  @override
  State<AlertesCameraScreen> createState() => _AlertesCameraScreenState();
}

class _AlertesCameraScreenState extends State<AlertesCameraScreen> {
  bool _afficherArchivees = false;

  Future<void> _archiverAlerte(String camId, String alerteId) async {
    await FirebaseDatabase.instance
        .ref('alertes/$camId/$alerteId')
        .update({'archivee': true});
  }

  String _formaterDate(int ts) =>
      DateFormat('dd/MM/yyyy à HH:mm')
          .format(DateTime.fromMillisecondsSinceEpoch(ts * 1000));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.camera.nom ?? widget.camera.id),
        backgroundColor: Colors.green,
        actions: [
          IconButton(
            icon: Icon(_afficherArchivees ? Icons.inbox : Icons.archive_outlined,
                color: Colors.white),
            tooltip: _afficherArchivees ? 'Voir les alertes actives' : 'Voir les archives',
            onPressed: () => setState(() => _afficherArchivees = !_afficherArchivees),
          ),
        ],
      ),
      body: StreamBuilder(
        stream: FirebaseDatabase.instance.ref('alertes/${widget.camera.id}').onValue,
        builder: (context, AsyncSnapshot<DatabaseEvent> snap) {
          if (snap.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (!snap.hasData || snap.data!.snapshot.value == null)
            return Center(child: Text(_afficherArchivees
                ? 'Aucune alerte archivée.'
                : 'Aucune alerte pour le moment.'));

          final entries = Map<String, dynamic>.from(snap.data!.snapshot.value as Map)
              .entries
              .where((e) {
                final v = Map<String, dynamic>.from(e.value as Map);
                return (v['archivee'] == true) == _afficherArchivees;
              })
              .toList()
            ..sort((a, b) => ((b.value['timestamp'] ?? 0) as int)
                .compareTo((a.value['timestamp'] ?? 0) as int));

          if (entries.isEmpty) {
            return Center(child: Text(_afficherArchivees
                ? 'Aucune alerte archivée.'
                : 'Aucune alerte pour le moment.'));
          }

          return ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final alerteId = entries[i].key;
              final a = Map<String, dynamic>.from(entries[i].value as Map);
              final String classe    = a['maladie'] ?? 'inconnu';
              final String plante    = extrairePlante(classe);
              final String maladie   = extraireMaladie(classe);
              final double confiance = (a['confiance'] ?? 0).toDouble();
              final String traitement= a['traitement'] ?? 'Aucun';
              final int    ts        = a['timestamp'] ?? 0;
              final bool   sain      = estSaine(classe);
              final bool   coherent  = widget.camera.plantes.contains(plante);
              final bool   phone     = a['source'] == 'telephone';

              return Dismissible(
                key: Key('${widget.camera.id}-$alerteId'),
                direction: _afficherArchivees
                    ? DismissDirection.none
                    : DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.archive, color: Colors.white),
                ),
                onDismissed: (_) => _archiverAlerte(widget.camera.id, alerteId),
                child: Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  color: !coherent ? Colors.orange.shade50
                      : sain ? Colors.green.shade50 : Colors.red.shade50,
                  child: ListTile(
                    leading: Icon(
                      !coherent ? Icons.help_outline
                          : sain ? Icons.check_circle : Icons.warning_amber_rounded,
                      color: !coherent ? Colors.orange
                          : sain ? Colors.green : Colors.red,
                      size: 36),
                    title: Row(children: [
                      Expanded(child: Text(
                        '${traduirePlante(plante)} — ${traduireMaladie(maladie)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                      )),
                      if (phone) _BadgeTelephone(),
                    ]),
                    subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(_formaterDate(ts),
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text('Confiance : ${confiance.toStringAsFixed(1)}%'),
                      Text('Traitement : $traitement',
    style: TextStyle(color: Colors.green.shade700)),
                      if (!coherent)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            '⚠️ Incohérence — vérifiez la config de cette caméra',
                            style: TextStyle(color: Colors.orange,
                                fontStyle: FontStyle.italic, fontSize: 12),
                          ),
                        ),
                    ]),
                    isThreeLine: true,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ── Widget badge "📱 Téléphone" ───────────────────────────
class _BadgeTelephone extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
        color: Colors.blue.shade100,
        borderRadius: BorderRadius.circular(8)),
    child: Text('📱',
        style: TextStyle(fontSize: 12, color: Colors.blue.shade700)),
  );
}