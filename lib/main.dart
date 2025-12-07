import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;

// ==========================================================
// 1. KONFIGURASI GLOBAL
// ==========================================================
// GANTI LINK INI SETIAP KALI RESTART COLAB / NGROK
const String API_URL = "https://jihar15-face-recognition-api.hf.space";

List<CameraDescription>? cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    cameras = await availableCameras();
  } on CameraException catch (e) {
    print('Error: $e.code\nError Message: $e.message');
  }
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Face AI',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: HomeScreen(),
    );
  }
}

// ==========================================================
// 2. HALAMAN UTAMA (MENU)
// ==========================================================
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Face AI System")),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.face_retouching_natural,
              size: 100,
              color: Colors.blueAccent,
            ),
            SizedBox(height: 20),
            Text(
              "Sistem Pengenalan Wajah",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 50),

            _buildMenuButton(
              context,
              "CEK WAJAH (Prediksi)",
              Icons.camera_alt,
              Colors.blue,
              PredictionScreen(),
            ),
            SizedBox(height: 20),
            _buildMenuButton(
              context,
              "DAFTAR BARU (Rekam)",
              Icons.person_add,
              Colors.orange,
              RegistrationScreen(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuButton(
    BuildContext context,
    String text,
    IconData icon,
    Color color,
    Widget page,
  ) {
    return SizedBox(
      width: 250,
      height: 60,
      child: ElevatedButton.icon(
        icon: Icon(icon, size: 28),
        label: Text(text, style: TextStyle(fontSize: 16)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
        ),
        onPressed: () =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      ),
    );
  }
}

// ==========================================================
// 3. HALAMAN PREDIKSI (AMBIL 1 FOTO)
// ==========================================================
class PredictionScreen extends StatefulWidget {
  @override
  _PredictionScreenState createState() => _PredictionScreenState();
}

class _PredictionScreenState extends State<PredictionScreen> {
  CameraController? controller;
  bool isBusy = false;
  String resultText = "Arahkan wajah & tekan tombol Scan";
  Color resultColor = Colors.black;

  // LOGIKA SWITCH CAMERA
  int selectedCameraIndex = 1; // Default 1 biasanya depan (0 belakang)

  @override
  void initState() {
    super.initState();
    // Cek dulu, kalau kamera cuma 1, paksa index 0
    if (cameras != null && cameras!.isNotEmpty) {
      // Coba cari kamera depan dulu sebagai default
      int frontIndex = cameras!.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      selectedCameraIndex = frontIndex != -1 ? frontIndex : 0;
      initCamera();
    }
  }

  // --- FUNGSI GANTI KAMERA YANG LEBIH AMAN (FIX CRASH) ---

  Future<void> initCamera() async {
    // 1. Cek apakah ada kamera
    if (cameras == null || cameras!.isEmpty) return;

    // 2. Ambil deskripsi kamera berdasarkan index yang dipilih
    var description = cameras![selectedCameraIndex];

    // 3. JIKA ADA CONTROLLER LAMA, MATIKAN DULU
    if (controller != null) {
      // Set ke null dulu biar UI loading (mencegah akses ke kamera mati)
      var oldController = controller;
      setState(() {
        controller = null;
      });

      // Tunggu sampai benar-benar mati
      await oldController?.dispose();
    }

    // 4. SIAPKAN CONTROLLER BARU
    // enableAudio: false penting agar tidak crash rebutan mic dengan fitur lain
    var newController = CameraController(
      description,
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.jpeg
          : ImageFormatGroup.bgra8888,
    );

    try {
      // 5. NYALAKAN KAMERA BARU
      await newController.initialize();

      // 6. UPDATE UI JIKA SUDAH SIAP
      if (mounted) {
        setState(() {
          controller = newController;
        });
      }
    } catch (e) {
      print("Camera Error: $e");
    }
  }

  void switchCamera() {
    if (cameras == null || cameras!.length < 2) return;
    if (isBusy) return; // Jangan ganti kalau lagi proses upload

    // Ganti Index
    setState(() {
      selectedCameraIndex = (selectedCameraIndex + 1) % cameras!.length;
    });

    // Init Ulang
    initCamera();
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  Future<void> captureAndPredict() async {
    if (controller == null || !controller!.value.isInitialized) return;
    if (isBusy) return;

    setState(() {
      isBusy = true;
      resultText = "Mengirim ke server...";
    });

    try {
      XFile file = await controller!.takePicture();

      var request = http.MultipartRequest(
        'POST',
        Uri.parse("$API_URL/predict"),
      );
      request.files.add(await http.MultipartFile.fromPath('file', file.path));

      var response = await request.send();
      var respStr = await response.stream.bytesToString();
      var json = jsonDecode(respStr);

      setState(() {
        if (json['status'] == 'success') {
          String name = json['name'];
          String gender = json['gender'];
          double conf = json['confidence'];

          resultText =
              "Halo, ${name.toUpperCase()}!\nGender: $gender\nAkurasi: ${conf.toStringAsFixed(1)}%";
          resultColor = conf > 70 ? Colors.green : Colors.red;
        } else {
          resultText = "Gagal: ${json['message']}";
          resultColor = Colors.red;
        }
      });
    } catch (e) {
      setState(() {
        resultText = "Error Koneksi: $e";
        resultColor = Colors.red;
      });
    } finally {
      setState(() {
        isBusy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (controller == null || !controller!.value.isInitialized)
      return Scaffold(body: Center(child: CircularProgressIndicator()));

    // Hitung skala agar full screen
    var camera = controller!.value;
    final size = MediaQuery.of(context).size;
    var scale = size.aspectRatio * camera.aspectRatio;
    if (scale < 1) scale = 1 / scale;

    return Scaffold(
      appBar: AppBar(
        title: Text("Mode Prediksi"),
        actions: [
          // TOMBOL SWITCH CAMERA DI POJOK KANAN ATAS
          IconButton(
            icon: Icon(Icons.cameraswitch),
            onPressed: switchCamera,
            tooltip: "Ganti Kamera",
          ),
        ],
      ),
      body: Stack(
        children: [
          Transform.scale(
            scale: scale,
            child: Center(child: CameraPreview(controller!)),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              padding: EdgeInsets.all(20),
              margin: EdgeInsets.only(bottom: 20, left: 20, right: 20),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    resultText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: resultColor,
                    ),
                  ),
                  SizedBox(height: 10),
                  isBusy
                      ? CircularProgressIndicator()
                      : ElevatedButton.icon(
                          onPressed: captureAndPredict,
                          icon: Icon(Icons.center_focus_strong),
                          label: Text("SCAN WAJAH"),
                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                              horizontal: 40,
                              vertical: 15,
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================================
// 4. HALAMAN REGISTER (BURST CAPTURE)
// ==========================================================
class RegistrationScreen extends StatefulWidget {
  @override
  _RegistrationScreenState createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  CameraController? controller;
  bool isRecording = false;
  List<XFile> capturedImages = [];
  double progress = 0.0;

  final nameController = TextEditingController();
  String genderVal = 'Male';
  String status = "Siap.";

  bool isAddNew = true;
  List<String> existingNames = [];
  String? selectedName;
  bool isLoadingNames = true;

  // SWITCH CAMERA STATE
  int selectedCameraIndex = 1;

  @override
  void initState() {
    super.initState();
    // Default kamera depan jika ada
    if (cameras != null && cameras!.isNotEmpty) {
      int frontIndex = cameras!.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      selectedCameraIndex = frontIndex != -1 ? frontIndex : 0;
      initCamera();
    }
    fetchExistingNames();
  }

  Future<void> initCamera() async {
    if (cameras == null || cameras!.isEmpty) return;
    if (controller != null) await controller!.dispose();

    controller = CameraController(
      cameras![selectedCameraIndex],
      ResolutionPreset.medium,
    );
    try {
      await controller!.initialize();
      if (mounted) setState(() {});
    } catch (e) {
      print("Camera Error: $e");
    }
  }

  void switchCamera() {
    if (cameras == null || cameras!.length < 2) return;
    // Jangan ganti kamera kalau lagi merekam!
    if (isRecording) return;

    setState(() {
      selectedCameraIndex = (selectedCameraIndex + 1) % cameras!.length;
    });
    initCamera();
  }

  Future<void> fetchExistingNames() async {
    try {
      var res = await http.get(Uri.parse("$API_URL/list_names"));
      var json = jsonDecode(res.body);
      if (json['status'] == 'success') {
        setState(() {
          existingNames = List<String>.from(json['names']);
          isLoadingNames = false;
          if (existingNames.isNotEmpty) selectedName = existingNames[0];
        });
      }
    } catch (e) {
      setState(() => isLoadingNames = false);
    }
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  Future<void> startBurstCapture() async {
    String finalName = isAddNew ? nameController.text : selectedName!;
    if (finalName.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Nama tidak boleh kosong!")));
      return;
    }

    setState(() {
      isRecording = true;
      capturedImages.clear();
      progress = 0;
      status = "Mulai merekam... Gerakkan kepala!";
    });

    int total = 20;
    for (int i = 0; i < total; i++) {
      if (!mounted) break;
      try {
        XFile file = await controller!.takePicture();
        capturedImages.add(file);
        setState(() {
          progress = (i + 1) / total;
          status = "Ambil foto ${i + 1}/$total. Gerak dikit...";
        });
        await Future.delayed(Duration(milliseconds: 300));
      } catch (e) {
        print(e);
      }
    }

    setState(() {
      status = "Mengirim ke server...";
    });
    await sendToColab(finalName);
  }

  Future<void> sendToColab(String name) async {
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse("$API_URL/register"),
      );
      request.fields['name'] = name;
      request.fields['gender'] = genderVal;

      for (var img in capturedImages) {
        request.files.add(await http.MultipartFile.fromPath('files', img.path));
      }

      var response = await request.send();
      var respStr = await response.stream.bytesToString();
      var json = jsonDecode(respStr);

      setState(() {
        isRecording = false;
        if (json['status'] == 'success') {
          _showSuccessDialog(name);
        } else {
          status = "Gagal: ${json['message']}";
        }
      });
    } catch (e) {
      setState(() {
        isRecording = false;
        status = "Error: $e";
      });
    }
  }

  void _showSuccessDialog(String name) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text("Sukses!"),
        content: Text("Data wajah untuk '$name' berhasil ditambahkan."),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            child: Text("OK"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (controller == null || !controller!.value.isInitialized)
      return Scaffold(body: Center(child: CircularProgressIndicator()));

    var camera = controller!.value;
    final size = MediaQuery.of(context).size;
    var scale = size.aspectRatio * camera.aspectRatio;
    if (scale < 1) scale = 1 / scale;

    return Scaffold(
      appBar: AppBar(
        title: Text("Daftar Wajah Baru"),
        actions: [
          // TOMBOL SWITCH DI HALAMAN REGISTER JUGA
          IconButton(
            icon: Icon(Icons.cameraswitch),
            onPressed: isRecording
                ? null
                : switchCamera, // Disable pas lagi rekam
            tooltip: "Ganti Kamera",
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Transform.scale(
                  scale: scale,
                  child: Center(child: CameraPreview(controller!)),
                ),
                if (isRecording)
                  Center(
                    child: Text(
                      status,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        backgroundColor: Colors.black54,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.all(16),
            height: 320,
            color: Colors.white,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: progress, color: Colors.green),
                  SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: RadioListTile<bool>(
                          title: Text("Orang Baru"),
                          value: true,
                          groupValue: isAddNew,
                          onChanged: (val) => setState(() => isAddNew = val!),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      Expanded(
                        child: RadioListTile<bool>(
                          title: Text("Data Lama"),
                          value: false,
                          groupValue: isAddNew,
                          onChanged: (val) {
                            if (existingNames.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text("Belum ada data lama!")),
                              );
                            } else {
                              setState(() => isAddNew = val!);
                            }
                          },
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                  if (isAddNew)
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        labelText: "Nama Baru",
                        border: OutlineInputBorder(),
                      ),
                      enabled: !isRecording,
                    )
                  else
                    isLoadingNames
                        ? Center(child: CircularProgressIndicator())
                        : DropdownButtonFormField<String>(
                            value: selectedName,
                            items: existingNames
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(e),
                                  ),
                                )
                                .toList(),
                            onChanged: isRecording
                                ? null
                                : (v) => setState(() => selectedName = v!),
                            decoration: InputDecoration(
                              labelText: "Pilih Nama",
                              border: OutlineInputBorder(),
                            ),
                          ),
                  SizedBox(height: 10),
                  DropdownButtonFormField(
                    value: genderVal,
                    items: ['Male', 'Female']
                        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                        .toList(),
                    onChanged: isRecording
                        ? null
                        : (v) => setState(() => genderVal = v.toString()),
                    decoration: InputDecoration(
                      labelText: "Gender",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SizedBox(height: 15),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      icon: Icon(Icons.camera),
                      onPressed: isRecording ? null : startBurstCapture,
                      label: Text(isRecording ? "MEREKAM..." : "MULAI REKAM"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isRecording
                            ? Colors.grey
                            : Colors.blue,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
