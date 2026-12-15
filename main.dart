import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

// ===========================================================================
// 1. SETTINGS  (paste your own apiKey from the Firebase console)
// ===========================================================================

const firebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyA_P3SD9Io7Oj4PcKoYcnvIs7-Y6nFK67M',
  authDomain: 'tolet-app-9b0b3.firebaseapp.com',
  projectId: 'tolet-app-9b0b3',
  storageBucket: 'tolet-app-9b0b3.firebasestorage.app',
  messagingSenderId: '203372987764',
  appId: '1:203372987764:web:fae07eb4423f6e76331821',
);

const cloudinaryCloudName = 're3gk0c8';
const cloudinaryPreset = 're3gk0c8';

const maxPhotos = 6;
const maxPhotoBytes = 9 * 1024 * 1024; // Cloudinary free limit is 10 MB
const maxVideoBytes = 40 * 1024 * 1024; // keeps videos inside the free limits

const roomColors = [
  Colors.teal,
  Colors.indigo,
  Colors.deepOrange,
  Colors.purple,
  Colors.brown,
];
const androidFirebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyAfZSW7F-cHyLZVzmyXPleWfayA2UwwOsM',
  projectId: 'tolet-app-9b0b3',
  storageBucket: 'tolet-app-9b0b3.firebasestorage.app',
  messagingSenderId: '203372987764',
  appId: '1:203372987764:android:739b5d74067c2a81331821',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final options = kIsWeb ? firebaseOptions : androidFirebaseOptions;
  if (options.apiKey.startsWith('PASTE') || options.appId.startsWith('PASTE')) {
    runApp(const ConfigErrorApp());
    return;
  }

  await Firebase.initializeApp(options: options);
  FirebaseAuth.instance.authStateChanges().listen(appState.onAuth);
  runApp(const MyApp());
}

class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Open main.dart, find PASTE_YOUR_API_KEY_HERE at the top, and replace it with the apiKey from your Firebase console. Then save and restart the app.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 2. DATA MODELS
// ===========================================================================

class Room {
  final String id, title, city, area, type, furnishing, electricity;
  final String owner, ownerId, ownerPhone;
  final int rent, deposit, water, busStand, colorIndex;
  final List<String> tenants, amenities, photoUrls;
  final String? videoUrl;
  final bool available;

  Room({
    required this.id,
    required this.title,
    required this.city,
    required this.area,
    required this.type,
    required this.furnishing,
    required this.electricity,
    required this.owner,
    required this.ownerId,
    required this.ownerPhone,
    required this.rent,
    required this.deposit,
    required this.water,
    required this.busStand,
    required this.colorIndex,
    required this.tenants,
    required this.amenities,
    required this.photoUrls,
    required this.videoUrl,
    required this.available,
  });

  Color get color => roomColors[colorIndex % roomColors.length];

  factory Room.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    String s(String k) => (m[k] ?? '').toString();
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    List<String> l(String k) => List<String>.from(m[k] ?? const []);
    return Room(
      id: d.id,
      title: s('title'),
      city: s('city'),
      area: s('area'),
      type: s('type'),
      furnishing: s('furnishing'),
      electricity: s('electricity'),
      owner: s('owner'),
      ownerId: s('ownerId'),
      ownerPhone: s('ownerPhone'),
      rent: n('rent'),
      deposit: n('deposit'),
      water: n('water'),
      busStand: n('busStand'),
      colorIndex: n('colorIndex'),
      tenants: l('tenants'),
      amenities: l('amenities'),
      photoUrls: l('photoUrls'),
      videoUrl: m['videoUrl'] as String?,
      available: (m['available'] ?? true) as bool,
    );
  }
}

class BookingRequest {
  final String id, roomId, roomTitle, roomArea, roomCity;
  final String ownerId, ownerName, ownerPhone;
  final String tenantId, tenantName, tenantPhone;
  final String status; // Pending, Accepted, Rejected

  BookingRequest({
    required this.id,
    required this.roomId,
    required this.roomTitle,
    required this.roomArea,
    required this.roomCity,
    required this.ownerId,
    required this.ownerName,
    required this.ownerPhone,
    required this.tenantId,
    required this.tenantName,
    required this.tenantPhone,
    required this.status,
  });

  factory BookingRequest.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    String s(String k) => (m[k] ?? '').toString();
    return BookingRequest(
      id: d.id,
      roomId: s('roomId'),
      roomTitle: s('roomTitle'),
      roomArea: s('roomArea'),
      roomCity: s('roomCity'),
      ownerId: s('ownerId'),
      ownerName: s('ownerName'),
      ownerPhone: s('ownerPhone'),
      tenantId: s('tenantId'),
      tenantName: s('tenantName'),
      tenantPhone: s('tenantPhone'),
      status: s('status').isEmpty ? 'Pending' : s('status'),
    );
  }
}

// ===========================================================================
// 3. APP STATE (listens to Firebase)
// ===========================================================================

class AppState extends ChangeNotifier {
  final _db = FirebaseFirestore.instance;

  bool authReady = false;
  User? authUser;
  bool profileLoaded = false;
  String name = '', phone = '', email = '';
  Set<String> saved = {};

  List<Room> rooms = [];
  List<BookingRequest> myRequests = [];
  List<BookingRequest> receivedRequests = [];

  final List<StreamSubscription> _subs = [];

  // ---- login state ----
  void onAuth(User? u) {
    authReady = true;
    _cancelSubs();
    _resetData();
    authUser = u;
    if (u != null) _start(u);
    notifyListeners();
  }

  void _resetData() {
    profileLoaded = false;
    name = '';
    phone = '';
    email = '';
    saved = {};
    rooms = [];
    myRequests = [];
    receivedRequests = [];
  }

  void _cancelSubs() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  void _start(User u) {
    _subs.add(_db.collection('users').doc(u.uid).snapshots().listen((s) {
      final d = s.data();
      if (d != null) {
        name = (d['name'] ?? '').toString();
        phone = (d['phone'] ?? '').toString();
        email = (d['email'] ?? '').toString();
        saved = Set<String>.from(d['saved'] ?? const []);
        profileLoaded = true;
        notifyListeners();
      }
    }, onError: (e) => debugPrint('user stream error: $e')));

    _subs.add(_db
        .collection('rooms')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen((q) {
      rooms = q.docs.map(Room.fromDoc).toList();
      notifyListeners();
    }, onError: (e) => debugPrint('rooms stream error: $e')));

    _subs.add(_db
        .collection('requests')
        .where('tenantId', isEqualTo: u.uid)
        .snapshots()
        .listen((q) {
      myRequests = q.docs.map(BookingRequest.fromDoc).toList();
      notifyListeners();
    }, onError: (e) => debugPrint('my requests error: $e')));

    _subs.add(_db
        .collection('requests')
        .where('ownerId', isEqualTo: u.uid)
        .snapshots()
        .listen((q) {
      receivedRequests = q.docs.map(BookingRequest.fromDoc).toList();
      notifyListeners();
    }, onError: (e) => debugPrint('received requests error: $e')));
  }

  Future<void> logout() => FirebaseAuth.instance.signOut();

  // ---- rooms ----
  bool isMine(Room r) => authUser != null && r.ownerId == authUser!.uid;

  Future<void> addRoom(Map<String, dynamic> data) async {
    await _db.collection('rooms').add(data);
  }

  Future<void> deleteRoom(Room r) async {
    final reqs = await _db
        .collection('requests')
        .where('roomId', isEqualTo: r.id)
        .where('ownerId', isEqualTo: authUser!.uid)
        .get();
    final batch = _db.batch();
    for (final d in reqs.docs) {
      batch.delete(d.reference);
    }
    batch.delete(_db.collection('rooms').doc(r.id));
    await batch.commit();
  }

  Future<void> setAvailable(Room r, bool value) async {
    await _db.collection('rooms').doc(r.id).update({'available': value});
  }

  // ---- saved rooms ----
  Future<void> toggleSave(String roomId) async {
    final uid = authUser?.uid;
    if (uid == null) return;
    final isSaved = saved.contains(roomId);
    if (isSaved) {
      saved.remove(roomId);
    } else {
      saved.add(roomId);
    }
    notifyListeners();
    await _db.collection('users').doc(uid).update({
      'saved': isSaved
          ? FieldValue.arrayRemove([roomId])
          : FieldValue.arrayUnion([roomId]),
    });
  }

  // ---- booking requests ----
  BookingRequest? myRequestFor(Room r) {
    for (final q in myRequests) {
      if (q.roomId == r.id) return q;
    }
    return null;
  }

  Future<void> sendRequest(Room r) async {
    final u = authUser;
    if (u == null || myRequestFor(r) != null) return;
    await _db.collection('requests').add({
      'roomId': r.id,
      'roomTitle': r.title,
      'roomArea': r.area,
      'roomCity': r.city,
      'ownerId': r.ownerId,
      'ownerName': r.owner,
      'ownerPhone': r.ownerPhone,
      'tenantId': u.uid,
      'tenantName': name,
      'tenantPhone': phone,
      'status': 'Pending',
      'createdAt': Timestamp.now(),
    });
  }

  Future<void> setStatus(BookingRequest q, String status) async {
    final batch = _db.batch();
    batch.update(_db.collection('requests').doc(q.id), {'status': status});
    if (status == 'Accepted') {
      batch.update(_db.collection('rooms').doc(q.roomId), {'available': false});
    }
    await batch.commit();
  }
}

final appState = AppState();

// ===========================================================================
// 4. HELPERS
// ===========================================================================

Future<String> uploadToCloudinary(
    Uint8List bytes,
    String filename, {
      required bool video,
    }) async {
  final type = video ? 'video' : 'image';
  final uri =
  Uri.parse('https://api.cloudinary.com/v1_1/$cloudinaryCloudName/$type/upload');
  final request = http.MultipartRequest('POST', uri)
    ..fields['upload_preset'] = cloudinaryPreset
    ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
  final response = await request.send();
  final body = await response.stream.bytesToString();
  if (response.statusCode != 200) {
    throw Exception('Cloudinary upload failed: $body');
  }
  final data = jsonDecode(body) as Map<String, dynamic>;
  return data['secure_url'] as String;
}

String optimizedImage(String url) =>
    url.replaceFirst('/upload/', '/upload/w_900,q_auto/');

Future<void> openLink(BuildContext context, String url) async {
  bool ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open. Try on your phone.')),
    );
  }
}

Future<void> callNumber(BuildContext context, String phone) =>
    openLink(context, 'tel:+91$phone');

Future<void> whatsappChat(BuildContext context, String phone, String text) =>
    openLink(context, 'https://wa.me/91$phone?text=${Uri.encodeComponent(text)}');

Color statusColor(String status) {
  switch (status) {
    case 'Accepted':
      return Colors.green.shade100;
    case 'Rejected':
      return Colors.red.shade100;
    default:
      return Colors.orange.shade100;
  }
}

Widget infoRow(IconData icon, String text) {
  return Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      children: [
        Icon(icon, size: 16, color: Colors.grey.shade700),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}

String authMessage(Object e) {
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'invalid-email':
        return 'Enter a valid email address';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Wrong email or password';
      case 'email-already-in-use':
        return 'This email is already registered. Try logging in.';
      case 'weak-password':
        return 'Password must be at least 6 characters';
      case 'network-request-failed':
        return 'No internet connection';
      case 'operation-not-allowed':
        return 'Email login is not enabled in Firebase';
      default:
        return e.message ?? 'Something went wrong';
    }
  }
  return 'Something went wrong: $e';
}

// ===========================================================================
// 5. APP ROOT
// ===========================================================================

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ToLet App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          if (!appState.authReady) return const SplashPage();
          if (appState.authUser == null) return const LoginPage();
          if (!appState.profileLoaded) return const SplashPage(showLogout: true);
          return const Shell();
        },
      ),
    );
  }
}

class SplashPage extends StatelessWidget {
  final bool showLogout;
  const SplashPage({super.key, this.showLogout = false});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('Loading...'),
            if (showLogout)
              TextButton(
                onPressed: appState.logout,
                child: const Text('Taking too long? Log out'),
              ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 6. LOGIN / SIGN UP (email + password)
// ===========================================================================

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signup = false;
  bool _busy = false;
  bool _hide = true;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      _snack('Enter your email and password');
      return;
    }
    if (_signup) {
      if (_name.text.trim().isEmpty) {
        _snack('Enter your name');
        return;
      }
      if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(_phone.text.trim())) {
        _snack('Enter a valid 10 digit mobile number');
        return;
      }
    }

    setState(() => _busy = true);
    try {
      if (_signup) {
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
          'name': _name.text.trim(),
          'phone': _phone.text.trim(),
          'email': email,
          'saved': <String>[],
        });
      } else {
        await FirebaseAuth.instance
            .signInWithEmailAndPassword(email: email, password: password);
      }
    } catch (e) {
      if (mounted) _snack(authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.home_work, size: 64, color: Colors.green.shade700),
                  const SizedBox(height: 8),
                  const Text('ToLet',
                      style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(_signup ? 'Create your account' : 'Log in to continue',
                      style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 24),
                  if (_signup) ...[
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'Your name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      decoration: const InputDecoration(
                        labelText: 'Mobile number (for calls and WhatsApp)',
                        prefixText: '+91 ',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: _hide,
                    decoration: InputDecoration(
                      labelText: 'Password (min 6 characters)',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                          : Text(_signup ? 'Sign up' : 'Log in'),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _signup = !_signup),
                    child: Text(_signup
                        ? 'Already have an account? Log in'
                        : 'New here? Create an account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 7. SHELL WITH BOTTOM NAVIGATION
// ===========================================================================

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const HomePage(),
      const SearchPage(),
      AddRoomPage(onPosted: () => setState(() => _index = 0)),
      const SavedPage(),
      const ProfilePage(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          NavigationDestination(icon: Icon(Icons.add_box_outlined), selectedIcon: Icon(Icons.add_box), label: 'Post'),
          NavigationDestination(icon: Icon(Icons.favorite_border), selectedIcon: Icon(Icons.favorite), label: 'Saved'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

// ===========================================================================
// 8. HOME FEED
// ===========================================================================

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ToLet', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final items = appState.rooms;
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No rooms posted yet.\nTap Post to add the first room.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            children: [for (final r in items) RoomCard(room: r)],
          );
        },
      ),
    );
  }
}

// ===========================================================================
// 9. PHOTO PAGER
// ===========================================================================

class PhotoPager extends StatefulWidget {
  final Room room;
  final double height;
  const PhotoPager({super.key, required this.room, this.height = 280});

  @override
  State<PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends State<PhotoPager> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final urls = widget.room.photoUrls;
    final count = urls.isEmpty ? 1 : urls.length;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(
        children: [
          PageView.builder(
            itemCount: count,
            onPageChanged: (p) => setState(() => _page = p),
            itemBuilder: (context, i) {
              if (urls.isEmpty) {
                return Container(
                  color: widget.room.color,
                  child: const Center(
                    child: Icon(Icons.photo_camera, color: Colors.white70, size: 40),
                  ),
                );
              }
              return Image.network(
                optimizedImage(urls[i]),
                fit: BoxFit.cover,
                width: double.infinity,
                loadingBuilder: (c, child, progress) => progress == null
                    ? child
                    : const Center(child: CircularProgressIndicator()),
                errorBuilder: (c, e, s) => const Center(
                  child: Icon(Icons.broken_image, size: 40, color: Colors.grey),
                ),
              );
            },
          ),
          if (count > 1)
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < count; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _page ? Colors.white : Colors.white54,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 10. VIDEO PLAYER
// ===========================================================================

class VideoTour extends StatefulWidget {
  final String url;
  const VideoTour({super.key, required this.url});

  @override
  State<VideoTour> createState() => _VideoTourState();
}

class _VideoTourState extends State<VideoTour> {
  VideoPlayerController? _c;
  bool _failed = false;
  late final List<String> _urls;

  @override
  void initState() {
    super.initState();
    final mp4 = widget.url
        .replaceFirst('/upload/', '/upload/f_mp4,vc_h264,q_auto/')
        .replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '.mp4');
    _urls = [mp4, widget.url];
    _load(0);
  }

  Future<void> _load(int i) async {
    if (i >= _urls.length) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(_urls[i]));
    try {
      await c.initialize();
    } catch (_) {
      await c.dispose();
      return _load(i + 1);
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    c.addListener(() {
      if (mounted) setState(() {});
    });
    setState(() => _c = c);
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text('Could not play this video.'),
      );
    }
    final c = _c;
    if (c == null) {
      return const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(
            aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
            child: VideoPlayer(c),
          ),
        ),
        Row(
          children: [
            IconButton(
              icon: Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow),
              onPressed: () => c.value.isPlaying ? c.pause() : c.play(),
            ),
            Expanded(child: VideoProgressIndicator(c, allowScrubbing: true)),
          ],
        ),
      ],
    );
  }
}

// ===========================================================================
// 11. ROOM CARD (feed post)
// ===========================================================================

class RoomCard extends StatelessWidget {
  final Room room;
  const RoomCard({super.key, required this.room});

  void _open(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RoomDetailPage(room: room)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = room;
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final saved = appState.saved.contains(r.id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: CircleAvatar(
                child: Text(r.owner.isEmpty ? '?' : r.owner[0].toUpperCase()),
              ),
              title: Text(r.owner, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${r.area}, ${r.city}'),
              trailing: Chip(
                label: Text(r.available ? 'Available' : 'Booked'),
                backgroundColor: r.available ? Colors.green.shade100 : Colors.red.shade100,
                visualDensity: VisualDensity.compact,
              ),
            ),
            GestureDetector(
              onTap: () => _open(context),
              child: PhotoPager(room: r),
            ),
            Row(
              children: [
                IconButton(
                  icon: Icon(saved ? Icons.favorite : Icons.favorite_border,
                      color: saved ? Colors.red : null),
                  onPressed: () => appState.toggleSave(r.id),
                ),
                IconButton(
                  icon: const Icon(Icons.call_outlined),
                  onPressed: () => callNumber(context, r.ownerPhone),
                ),
                IconButton(
                  icon: const Icon(Icons.chat_bubble_outline),
                  onPressed: () => whatsappChat(
                    context,
                    r.ownerPhone,
                    'Hi, I am interested in your room "${r.title}" in ${r.area}, ${r.city}.',
                  ),
                ),
                const Spacer(),
                if (r.videoUrl != null)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.videocam_outlined, size: 18),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text('${r.type} · ${r.furnishing}',
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('₹${r.rent}/month',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  Text(r.title),
                  infoRow(Icons.account_balance_wallet_outlined,
                      'Deposit ₹${r.deposit}  ·  Water ₹${r.water}/month'),
                  infoRow(Icons.directions_bus_outlined,
                      '${r.busStand} m from bus stand'),
                  infoRow(Icons.bolt_outlined, 'Electricity: ${r.electricity}'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final t in r.tenants)
                        Chip(label: Text(t), visualDensity: VisualDensity.compact),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
          ],
        );
      },
    );
  }
}

// ===========================================================================
// 12. ROOM DETAILS PAGE
// ===========================================================================

class RoomDetailPage extends StatelessWidget {
  final Room room;
  const RoomDetailPage({super.key, required this.room});

  @override
  Widget build(BuildContext context) {
    final r = room;
    return Scaffold(
      appBar: AppBar(title: Text(r.title)),
      body: ListView(
        children: [
          PhotoPager(room: r, height: 300),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('₹${r.rent}/month',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('${r.area}, ${r.city}'),
                const Divider(height: 28),
                infoRow(Icons.home_outlined, '${r.type} · ${r.furnishing}'),
                infoRow(Icons.account_balance_wallet_outlined, 'Deposit: ₹${r.deposit}'),
                infoRow(Icons.water_drop_outlined, 'Water bill: ₹${r.water}/month'),
                infoRow(Icons.bolt_outlined, 'Electricity: ${r.electricity}'),
                infoRow(Icons.directions_bus_outlined, '${r.busStand} metres from bus stand'),
                infoRow(Icons.people_outline, 'Allowed: ${r.tenants.join(', ')}'),
                infoRow(Icons.person_outline, 'Owner: ${r.owner}'),
                const SizedBox(height: 16),
                const Text('Amenities', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final a in r.amenities) Chip(label: Text(a)),
                    if (r.amenities.isEmpty) const Text('None listed'),
                  ],
                ),
                if (r.videoUrl != null) ...[
                  const SizedBox(height: 20),
                  const Text('Video tour', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  VideoTour(url: r.videoUrl!),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ListenableBuilder(
            listenable: appState,
            builder: (context, _) {
              final mine = appState.isMine(r);
              final req = appState.myRequestFor(r);

              String label;
              VoidCallback? onTap;
              if (mine) {
                label = 'This is your room';
              } else if (req != null) {
                label = 'Request ${req.status.toLowerCase()}';
              } else if (!r.available) {
                label = 'Not available';
              } else {
                label = 'Request to book';
                onTap = () async {
                  await appState.sendRequest(r);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Booking request sent to owner')),
                    );
                  }
                };
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!mine)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.call),
                            label: const Text('Call'),
                            onPressed: () => callNumber(context, r.ownerPhone),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.chat),
                            label: const Text('WhatsApp'),
                            onPressed: () => whatsappChat(
                              context,
                              r.ownerPhone,
                              'Hi, I am interested in your room "${r.title}" in ${r.area}, ${r.city} (₹${r.rent}/month).',
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (!mine) const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(onPressed: onTap, child: Text(label)),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 13. SEARCH
// ===========================================================================

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _city = '';
  double _maxRent = 50000;
  double _maxBus = 5000;
  String? _type;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search rooms')),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final results = appState.rooms.where((r) {
            if (_city.trim().isNotEmpty &&
                !r.city.toLowerCase().contains(_city.trim().toLowerCase())) {
              return false;
            }
            if (r.rent > _maxRent) return false;
            if (r.busStand > _maxBus) return false;
            if (_type != null && r.type != _type) return false;
            return true;
          }).toList();

          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'City (e.g. Hyderabad)',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _city = v),
                    ),
                    const SizedBox(height: 12),
                    Text('Max rent: ₹${_maxRent.round()}'),
                    Slider(
                      value: _maxRent,
                      min: 1000,
                      max: 50000,
                      divisions: 49,
                      onChanged: (v) => setState(() => _maxRent = v),
                    ),
                    Text('Max distance from bus stand: ${_maxBus.round()} m'),
                    Slider(
                      value: _maxBus,
                      min: 100,
                      max: 5000,
                      divisions: 49,
                      onChanged: (v) => setState(() => _maxBus = v),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final t in ['Single room', '1 BHK', '2 BHK', 'PG'])
                          ChoiceChip(
                            label: Text(t),
                            selected: _type == t,
                            onSelected: (s) => setState(() => _type = s ? t : null),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('${results.length} rooms found',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const Divider(height: 1),
              for (final r in results) RoomCard(room: r),
            ],
          );
        },
      ),
    );
  }
}

// ===========================================================================
// 14. POST A ROOM (photos + video)
// ===========================================================================

class AddRoomPage extends StatefulWidget {
  final VoidCallback onPosted;
  const AddRoomPage({super.key, required this.onPosted});

  @override
  State<AddRoomPage> createState() => _AddRoomPageState();
}

class _AddRoomPageState extends State<AddRoomPage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _city = TextEditingController();
  final _area = TextEditingController();
  final _rent = TextEditingController();
  final _deposit = TextEditingController();
  final _water = TextEditingController();
  final _bus = TextEditingController();
  final _picker = ImagePicker();

  final _roomTypes = ['Single room', '1 BHK', '2 BHK', 'PG'];
  final _tenantTypes = ['Bachelors', 'Family', 'Students'];
  final _furnishings = ['Unfurnished', 'Semi furnished', 'Furnished'];
  final _electricityOptions = ['Based on meter reading', 'Fixed amount', 'Included in rent'];
  final _amenityOptions = ['WiFi', 'Parking', 'Attached bathroom', 'Water 24/7', 'Power backup'];

  String _roomType = 'Single room';
  String _furnishing = 'Unfurnished';
  String _electricity = 'Based on meter reading';
  final Set<String> _tenants = {'Bachelors'};
  final Set<String> _amenities = {};

  final List<XFile> _photos = [];
  final List<Uint8List> _photoBytes = [];
  XFile? _video;
  int _videoSize = 0;

  bool _posting = false;
  String _progress = '';

  @override
  void dispose() {
    for (final c in [_title, _city, _area, _rent, _deposit, _water, _bus]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickPhotos() async {
    final room = maxPhotos - _photos.length;
    if (room <= 0) {
      _snack('You can add up to $maxPhotos photos');
      return;
    }
    try {
      final files = await _picker.pickMultiImage(imageQuality: 70, maxWidth: 1280);
      for (final f in files.take(room)) {
        final bytes = await f.readAsBytes();
        if (bytes.length > maxPhotoBytes) {
          _snack('${f.name} is too large (max 9 MB)');
          continue;
        }
        _photos.add(f);
        _photoBytes.add(bytes);
      }
      if (files.length > room) _snack('Only $maxPhotos photos allowed');
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) _snack('Could not open photos. Please try again.');
    }
  }

  Future<void> _pickVideo() async {
    try {
      final f = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 30),
      );
      if (f == null) return;
      final size = await f.length();
      if (size > maxVideoBytes) {
        _snack('Video is too large. Please choose one under 40 MB (about 30 seconds).');
        return;
      }
      setState(() {
        _video = f;
        _videoSize = size;
      });
    } catch (e) {
      if (mounted) _snack('Could not open videos. Please try again.');
    }
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  String? _number(String? v) {
    if (v == null || v.trim().isEmpty) return 'Required';
    if (int.tryParse(v.trim()) == null) return 'Enter a whole number';
    return null;
  }

  Future<void> _submit() async {
    if (_posting) return;
    final user = appState.authUser;
    if (user == null) return;
    if (_photos.isEmpty) {
      _snack('Please add at least one photo');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_tenants.isEmpty) {
      _snack('Select at least one tenant type');
      return;
    }

    setState(() {
      _posting = true;
      _progress = 'Starting upload...';
    });
    try {
      final urls = <String>[];
      for (int i = 0; i < _photoBytes.length; i++) {
        setState(() => _progress = 'Uploading photo ${i + 1} of ${_photoBytes.length}...');
        final name = _photos[i].name.isEmpty ? 'room_$i.jpg' : _photos[i].name;
        urls.add(await uploadToCloudinary(_photoBytes[i], name, video: false));
      }

      String? videoUrl;
      if (_video != null) {
        setState(() => _progress = 'Uploading video (this can take a minute)...');
        final bytes = await _video!.readAsBytes();
        final name = _video!.name.isEmpty ? 'tour.mp4' : _video!.name;
        videoUrl = await uploadToCloudinary(bytes, name, video: true);
      }

      setState(() => _progress = 'Saving room...');
      await appState.addRoom({
        'title': _title.text.trim(),
        'city': _city.text.trim(),
        'area': _area.text.trim(),
        'type': _roomType,
        'furnishing': _furnishing,
        'electricity': _electricity,
        'owner': appState.name,
        'ownerId': user.uid,
        'ownerPhone': appState.phone,
        'rent': int.parse(_rent.text.trim()),
        'deposit': int.parse(_deposit.text.trim()),
        'water': int.parse(_water.text.trim()),
        'busStand': int.parse(_bus.text.trim()),
        'tenants': _tenants.toList(),
        'amenities': _amenities.toList(),
        'photoUrls': urls,
        'videoUrl': videoUrl,
        'colorIndex': appState.rooms.length % roomColors.length,
        'available': true,
        'createdAt': Timestamp.now(),
      });

      for (final c in [_title, _city, _area, _rent, _deposit, _water, _bus]) {
        c.clear();
      }
      if (mounted) {
        setState(() {
          _photos.clear();
          _photoBytes.clear();
          _video = null;
          _videoSize = 0;
          _amenities.clear();
          _tenants
            ..clear()
            ..add('Bachelors');
        });
        _snack('Room posted');
        widget.onPosted();
      }
    } catch (e) {
      if (mounted) _snack('Could not post the room: $e');
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Widget _heading(String t) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
  );

  Widget _field(TextEditingController c, String label,
      {bool numeric = false, String? prefix, String? suffix}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        keyboardType: numeric ? TextInputType.number : TextInputType.text,
        validator: numeric ? _number : _required,
        decoration: InputDecoration(
          labelText: label,
          prefixText: prefix,
          suffixText: suffix,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _single(List<String> options, String selected, void Function(String) set) {
    return Wrap(
      spacing: 8,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o),
            selected: selected == o,
            onSelected: (_) => setState(() => set(o)),
          ),
      ],
    );
  }

  Widget _multi(List<String> options, Set<String> selected) {
    return Wrap(
      spacing: 8,
      children: [
        for (final o in options)
          FilterChip(
            label: Text(o),
            selected: selected.contains(o),
            onSelected: (v) => setState(() => v ? selected.add(o) : selected.remove(o)),
          ),
      ],
    );
  }

  Widget _photoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 100,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: _pickPhotos,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined),
                        SizedBox(height: 4),
                        Text('Add photos', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
              for (int i = 0; i < _photoBytes.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(_photoBytes[i],
                            width: 100, height: 100, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _photos.removeAt(i);
                            _photoBytes.removeAt(i);
                          }),
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(3),
                            child: const Icon(Icons.close, color: Colors.white, size: 14),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('${_photos.length}/$maxPhotos photos',
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }

  Widget _videoSection() {
    if (_video == null) {
      return OutlinedButton.icon(
        icon: const Icon(Icons.videocam_outlined),
        label: const Text('Add a video (optional, up to 30 sec)'),
        onPressed: _pickVideo,
      );
    }
    final mb = (_videoSize / (1024 * 1024)).toStringAsFixed(1);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.movie_outlined),
        title: Text(_video!.name.isEmpty ? 'Selected video' : _video!.name,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('$mb MB'),
        trailing: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() {
            _video = null;
            _videoSize = 0;
          }),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Post a room')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _heading('Photos'),
            _photoSection(),
            _heading('Video'),
            _videoSection(),
            _heading('Basic details'),
            _field(_title, 'Title (e.g. Single room near bus stand)'),
            _field(_city, 'City'),
            _field(_area, 'Area / locality'),
            _heading('Room type'),
            _single(_roomTypes, _roomType, (v) => _roomType = v),
            _heading('Furnishing'),
            _single(_furnishings, _furnishing, (v) => _furnishing = v),
            _heading('Charges'),
            _field(_rent, 'Rent per month', numeric: true, prefix: '₹ '),
            _field(_deposit, 'Deposit', numeric: true, prefix: '₹ '),
            _field(_water, 'Water bill per month', numeric: true, prefix: '₹ '),
            DropdownButtonFormField<String>(
              value: _electricity,
              decoration: const InputDecoration(
                labelText: 'Electricity bill',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final e in _electricityOptions)
                  DropdownMenuItem(value: e, child: Text(e)),
              ],
              onChanged: (v) => setState(() => _electricity = v!),
            ),
            _heading('Location'),
            _field(_bus, 'Distance from bus stand', numeric: true, suffix: 'metres'),
            _heading('Allowed tenants'),
            _multi(_tenantTypes, _tenants),
            _heading('Amenities'),
            _multi(_amenityOptions, _amenities),
            const SizedBox(height: 24),
            if (_posting) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_progress, textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ],
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _posting ? null : _submit,
                child: Text(_posting ? 'Posting...' : 'Post room'),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 15. SAVED
// ===========================================================================

class SavedPage extends StatelessWidget {
  const SavedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved rooms')),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final items = appState.rooms.where((r) => appState.saved.contains(r.id)).toList();
          if (items.isEmpty) {
            return const Center(child: Text('Tap the heart on a room to save it'));
          }
          return ListView(children: [for (final r in items) RoomCard(room: r)]);
        },
      ),
    );
  }
}

// ===========================================================================
// 16. PROFILE
// ===========================================================================

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Widget _sectionTitle(String t) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 4),
    child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
  );

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(t, style: const TextStyle(color: Colors.grey)),
  );

  Future<void> _confirmDelete(BuildContext context, Room r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this room?'),
        content: Text('"${r.title}" and its requests will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await appState.deleteRoom(r);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final mine = appState.rooms.where((r) => appState.isMine(r)).toList();
          final received = appState.receivedRequests;
          final sent = appState.myRequests;
          final name = appState.name;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: CircleAvatar(
                  radius: 36,
                  child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                      style: const TextStyle(fontSize: 28)),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Center(
                child: Text('+91 ${appState.phone}  ·  ${appState.email}',
                    style: const TextStyle(color: Colors.grey)),
              ),
              const SizedBox(height: 8),
              Center(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.logout),
                  label: const Text('Log out'),
                  onPressed: appState.logout,
                ),
              ),

              _sectionTitle('Requests received (as owner)'),
              if (received.isEmpty) _empty('No requests yet.'),
              for (final q in received)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('${q.tenantName} · +91 ${q.tenantPhone}',
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            Chip(
                              label: Text(q.status),
                              backgroundColor: statusColor(q.status),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        Text('Wants: ${q.roomTitle}'),
                        const SizedBox(height: 8),
                        if (q.status == 'Pending')
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => appState.setStatus(q, 'Rejected'),
                                  child: const Text('Reject'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: () => appState.setStatus(q, 'Accepted'),
                                  child: const Text('Accept'),
                                ),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.call),
                                label: const Text('Call'),
                                onPressed: () => callNumber(context, q.tenantPhone),
                              ),
                              TextButton.icon(
                                icon: const Icon(Icons.chat),
                                label: const Text('WhatsApp'),
                                onPressed: () => whatsappChat(
                                  context,
                                  q.tenantPhone,
                                  'Hi ${q.tenantName}, about your request for "${q.roomTitle}".',
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),

              _sectionTitle('My rooms (as owner)'),
              if (mine.isEmpty) _empty('No rooms posted yet. Use the Post tab.'),
              for (final r in mine)
                Card(
                  child: ListTile(
                    title: Text(r.title),
                    subtitle: Text('₹${r.rent}/month · ${r.available ? 'Available' : 'Booked'}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: r.available,
                          onChanged: (v) => appState.setAvailable(r, v),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _confirmDelete(context, r),
                        ),
                      ],
                    ),
                  ),
                ),

              _sectionTitle('My requests (as tenant)'),
              if (sent.isEmpty) _empty('No requests yet. Open a room and tap Request to book.'),
              for (final q in sent)
                Card(
                  child: ListTile(
                    title: Text(q.roomTitle),
                    subtitle: Text('${q.roomArea}, ${q.roomCity} · Owner: ${q.ownerName}'),
                    trailing: Chip(
                      label: Text(q.status),
                      backgroundColor: statusColor(q.status),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
