import 'package:flutter/services.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'dart:convert';
import 'dart:async';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
Widget bbmAvatar(String name, String? photoBase64, {double radius = 24, double fontSize = 18}) {
  final initial = name.trim().isNotEmpty ? name.trim().toUpperCase() : '?';
  if (photoBase64 != null && photoBase64.isNotEmpty) {
    try {
      return CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFF0088CC),
        backgroundImage: MemoryImage(base64Decode(photoBase64)),
      );
    } catch (_) {}
  }
  return CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xFF0088CC),
    child: Text(initial, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: fontSize)),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (e) {
    debugPrint('Firebase init info: $e');
  }
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: AuthGate(),
  ));
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasData) return const BBMMainScreen();
        return const LoginScreen();
      },
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  bool _loading = false;

  String _generatePIN() {
    const chars = '0123456789ABCDEF';
    final rnd = Random();
    return List.generate(8, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  Future<void> _registerOrEnter() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _loading = true);

    try {
      final pin = _generatePIN();
      final email = '${pin.toLowerCase()}@bbm.app';
      final pass = 'BBM_$pin';

      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: pass,
      );

      await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).set({
        'uid': cred.user!.uid,
        'name': name,
        'pin': pin,
        'status': 'Tersedia di BBM!',
        'contacts': [],
      });

      await FirebaseFirestore.instance.collection('feeds').add({
        'name': name,
        'content': 'Baru saja bergabung di BBM dengan PIN: $pin',
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color bbmBlue = Color(0xFF0073B7);
    return Scaffold(
      backgroundColor: bbmBlue,
      body: Center(
        child: Container(
          width: 340,
          padding: const EdgeInsets.all(24),
          color: Colors.white,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.chat_bubble, size: 60, color: bbmBlue),
              const SizedBox(height: 12),
              const Text('BBM Messenger', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: bbmBlue)),
              const SizedBox(height: 6),
              const Text('Masukkan nama untuk mendapatkan PIN 8 digit otomatis', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 20),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Nama Tampilan Anda', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 45,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: bbmBlue),
                  onPressed: _loading ? null : _registerOrEnter,
                  child: _loading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text('Dapatkan PIN & Masuk', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class BBMMainScreen extends StatefulWidget {
  const BBMMainScreen({super.key});

  @override
  State<BBMMainScreen> createState() => _BBMMainScreenState();
}

class _BBMMainScreenState extends State<BBMMainScreen> with SingleTickerProviderStateMixin {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final TextEditingController _statusCtrl = TextEditingController();
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  late TabController _tabCtrl;
  bool _isSearching = false;
  String _searchQuery = '';

  final List<String> _tabTitles = ['Chats', 'Feeds', 'Contacts', 'Groups & Me'];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _tabCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _statusCtrl.dispose();
    _pinCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatTime(Timestamp? ts) {
    if (ts == null) return '';
    final dt = ts.toDate();
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$min $ampm';
  }

  Future<void> _addContactByPin() async {
    final targetPin = _pinCtrl.text.trim().toUpperCase();
    if (targetPin.isEmpty) return;

    final query = await FirebaseFirestore.instance.collection('users').where('pin', isEqualTo: targetPin).get();
    if (query.docs.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PIN tidak ditemukan!')));
      return;
    }

    final friendDoc = query.docs.first;
    final friendUid = friendDoc['uid'];
    if (friendUid == uid) return;

    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'contacts': FieldValue.arrayUnion([friendUid])
    });
    await FirebaseFirestore.instance.collection('users').doc(friendUid).update({
      'contacts': FieldValue.arrayUnion([uid])
    });

    _pinCtrl.clear();
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Berhasil menambahkan ${friendDoc['name']}!')));
    }
  }

  void _showAddPinDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Undang via PIN BBM'),
        content: TextField(
          controller: _pinCtrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'Contoh: A7F29B1C', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          ElevatedButton(onPressed: _addContactByPin, child: const Text('Undang')),
        ],
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    const Color bbmBlue = Color(0xFF0088CC);

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
      builder: (context, userSnap) {
        if (!userSnap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final userData = userSnap.data!.data() as Map<String, dynamic>;
        final myName = userData['name'] ?? 'Pengguna';
        final myPin = userData['pin'] ?? '00000000';
        final myStatus = userData['status'] ?? '';
        final List contacts = userData['contacts'] ?? [];

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: bbmBlue,
            iconTheme: const IconThemeData(color: Colors.white),
            leading: IconButton(
              icon: const Icon(Icons.menu, color: Colors.white),
              onPressed: () => _tabCtrl.animateTo(3),
            ),
            title: _isSearching
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Cari nama kontak...',
                      hintStyle: TextStyle(color: Colors.white70),
                      border: InputBorder.none,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
                  )
                : Text(_tabTitles[_tabCtrl.index], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            actions: [
              IconButton(
                icon: Icon(_isSearching ? Icons.close : Icons.search, color: Colors.white),
                tooltip: 'Cari',
                onPressed: () {
                  setState(() {
                    _isSearching = !_isSearching;
                    if (!_isSearching) {
                      _searchCtrl.clear();
                      _searchQuery = '';
                    }
                  });
                },
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (val) {
                  if (val == 'invite') _showAddPinDialog();
                  if (val == 'logout') FirebaseAuth.instance.signOut();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'invite', child: Text('Undang via PIN BBM')),
                  PopupMenuItem(value: 'logout', child: Text('Keluar Akun')),
                ],
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Container(
                color: const Color(0xFFF5F5F5),
                child: TabBar(
                  controller: _tabCtrl,
                  indicatorColor: bbmBlue,
                  indicatorWeight: 3,
                  labelColor: bbmBlue,
                  unselectedLabelColor: Colors.grey.shade600,
                  tabs: const [
                    Tab(icon: Icon(Icons.chat)),
                    Tab(icon: Icon(Icons.sync)),
                    Tab(icon: Icon(Icons.person)),
                    Tab(icon: Icon(Icons.groups)),
                  ],
                ),
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton(
            backgroundColor: bbmBlue,
            onPressed: _showAddPinDialog,
            child: const Icon(Icons.rate_review, color: Colors.white),
          ),
          body: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildChatsTab(contacts),
              _buildFeedsTab(),
              _buildContactsTab(contacts),
              _buildProfileTab(myName, myPin, myStatus, userData['availability'] ?? 'Ada', userData['photo']),
            ],
          ),
        );
      },
    );
  }
  Widget _buildChatsTab(List contacts) {
    final filtered = contacts.toList();
    if (filtered.isEmpty) {
      return const Center(child: Text('Belum ada obrolan.\nKlik tombol biru di pojok kanan bawah untuk tambah PIN!', textAlign: TextAlign.center));
    }
    return ListView.separated(
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
      itemBuilder: (context, index) {
        final friendUid = filtered[index];
        final ids = [uid, friendUid]..sort();
        final chatRoomId = ids.join('_');

        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance.collection('users').doc(friendUid).get(),
          builder: (context, userSnap) {
            if (!userSnap.hasData) return const SizedBox.shrink();
            final fData = userSnap.data!.data() as Map<String, dynamic>;
            final friendName = fData['name'] ?? '';
            if (_searchQuery.isNotEmpty && !friendName.toLowerCase().contains(_searchQuery)) {
              return const SizedBox.shrink();
            }

            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('chats')
                  .doc(chatRoomId)
                  .collection('messages')
                  .orderBy('timestamp', descending: true)
                  .limit(1)
                  .snapshots(),
              builder: (context, msgSnap) {
                String lastText = fData['status'] ?? '';
                String timeText = '';
                bool hasMsg = false;
                bool isMe = false;
                bool isRead = false;

                if (msgSnap.hasData && msgSnap.data!.docs.isNotEmpty) {
                  hasMsg = true;
                  final lastM = msgSnap.data!.docs.first.data() as Map<String, dynamic>;
                  lastText = lastM['text'] ?? '';
                  isMe = lastM['senderId'] == uid;
                  isRead = lastM['read'] ?? false;
                  timeText = _formatTime(lastM['timestamp'] as Timestamp?);
                }

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  leading: bbmAvatar(friendName, fData['photo'], radius: 24, fontSize: 18),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        friendName,
                        style: TextStyle(
                          fontWeight: (hasMsg && !isMe && !isRead) ? FontWeight.w900 : FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(timeText, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        if (hasMsg && isMe)
                          Container(
                            width: 16,
                            height: 16,
                            margin: const EdgeInsets.only(right: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isRead ? const Color(0xFF7CB342) : const Color(0xFF005B7F),
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              isRead ? 'R' : 'D',
                              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                            ),
                          )
                        else if (hasMsg && !isMe)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(Icons.circle, size: 8, color: !isRead ? const Color(0xFF0088CC) : Colors.grey),
                          ),
                        Expanded(
                          child: Text(
                            lastText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: (hasMsg && !isMe && !isRead) ? Colors.black87 : Colors.grey.shade700,
                              fontWeight: (hasMsg && !isMe && !isRead) ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RealChatRoom(
                        myUid: uid,
                        friendUid: friendUid,
                        friendName: friendName,
                        friendStatus: fData['status'] ?? '',
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildFeedsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('feeds').orderBy('timestamp', descending: true).snapshots(),
      builder: (context, feedSnap) {
        if (!feedSnap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = feedSnap.data!.docs;
        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final f = docs[i].data() as Map<String, dynamic>;
            final name = f['name'] ?? '';
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: Colors.grey.shade400,
                child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white)),
              ),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('"${f['content'] ?? ''}"'),
            );
          },
        );
      },
    );
  }

  Widget _buildContactsTab(List contacts) {
    if (contacts.isEmpty) {
      return const Center(child: Text('Belum ada kontak.\nKlik tombol biru di pojok kanan bawah untuk tambah PIN!'));
    }
    return ListView.separated(
      itemCount: contacts.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
      itemBuilder: (context, index) {
        final friendUid = contacts[index];
        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance.collection('users').doc(friendUid).get(),
          builder: (context, snap) {
            if (!snap.hasData) return const SizedBox.shrink();
            final fData = snap.data!.data() as Map<String, dynamic>;
            final name = fData['name'] ?? '';
            if (_searchQuery.isNotEmpty && !name.toLowerCase().contains(_searchQuery)) {
              return const SizedBox.shrink();
            }
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFF0088CC),
                child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white)),
              ),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(fData['status'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text('PIN: ${fData['pin']}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RealChatRoom(
                    myUid: uid,
                    friendUid: friendUid,
                    friendName: name,
                    friendStatus: fData['status'] ?? '',
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

    bool get _isId => View.of(context).platformDispatcher.locale.languageCode == 'id';
  String _tr(String idText, String enText) => _isId ? idText : enText;

    void _showEditProfileDialog(String currentName, String currentAvailability) {
    final nameCtrl = TextEditingController(text: currentName);
    final List<String> presets = _isId
        ? ['Ada', 'Sibuk', 'Sedang Rapat', 'Di Sekolah', 'Hanya BBM']
        : ['Available', 'Busy', 'In a Meeting', 'At School', 'BBM Only'];
    String selectedAvail = presets.contains(currentAvailability) ? currentAvailability : presets.first;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(_tr('Ubah Profil BBM', 'Edit BBM Profile')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: _tr('Nama Tampilan', 'Display Name'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 14),
                Text(_tr('Status Ketersediaan:', 'Availability Status:'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: presets.map((st) {
                    final active = selectedAvail == st;
                    return ChoiceChip(
                      label: Text(st),
                      selected: active,
                      selectedColor: const Color(0xFF0088CC),
                      labelStyle: TextStyle(color: active ? Colors.white : Colors.black87, fontSize: 12),
                      onSelected: (_) => setDlgState(() => selectedAvail = st),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_tr('Batal', 'Cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0088CC)),
              onPressed: () async {
                final newName = nameCtrl.text.trim().isEmpty ? currentName : nameCtrl.text.trim();
                Navigator.pop(ctx);
                await FirebaseFirestore.instance.collection('users').doc(uid).update({
                  'name': newName,
                  'availability': selectedAvail,
                });
              },
              child: Text(_tr('Simpan', 'Save'), style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
  void _showQrPinDialog(String name, String pin) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('$name - PIN BBM', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFF0088CC), width: 3), borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.qr_code_2, size: 140, color: Color(0xFF0088CC)),
            ),
            const SizedBox(height: 12),
            SelectableText(pin, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 2, color: Color(0xFF0088CC))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(_tr('Tutup', 'Close'))),
        ],
      ),
    );
  }

    Future<void> _pickProfilePhoto(String myName) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 360,
      maxHeight: 360,
      imageQuality: 80,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final b64 = base64Encode(bytes);
    await FirebaseFirestore.instance.collection('users').doc(uid).update({'photo': b64});
    await FirebaseFirestore.instance.collection('feeds').add({
      'uid': uid,
      'name': myName,
      'content': _tr('memperbarui foto profilnya', 'updated display picture'),
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  
  Widget _buildProfileTab(String myName, String myPin, String myStatus, [String myAvail = 'Ada', String? myPhoto]) {
    const Color bbmBlue = Color(0xFF0088CC);
    final now = DateTime.now();
    final timeNow = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final displayAvail = myAvail.isEmpty ? _tr('Ada', 'Available') : myAvail;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: bbmBlue,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.qr_code, color: Colors.white),
                      tooltip: 'QR PIN',
                      onPressed: () => _showQrPinDialog(myName, myPin),
                    ),
                  ],
                ),
                GestureDetector(
  onTap: () => _pickProfilePhoto(myName),
  child: Stack(
    alignment: Alignment.bottomRight,
    children: [
      bbmAvatar(myName, myPhoto, radius: 42, fontSize: 36),
      Container(
        padding: const EdgeInsets.all(5),
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: const Icon(Icons.camera_alt, size: 16, color: Color(0xFF0088CC)),
      ),
    ],
  ),
),

                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(width: 40),
                    Expanded(
                      child: Column(
                        children: [
                          Text(myName, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 2),
                          Text(displayAvail, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.white, size: 20),
                      onPressed: () => _showEditProfileDialog(myName, displayAvail),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _statusCtrl,
                    decoration: InputDecoration(
                      hintText: _tr('Apa yang Anda pikirkan?', "What's on your mind?"),
                      hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                      border: InputBorder.none,
                    ),
                    onSubmitted: (val) async {
                      if (val.trim().isEmpty) return;
                      await FirebaseFirestore.instance.collection('users').doc(uid).update({'status': val.trim()});
                      await FirebaseFirestore.instance.collection('feeds').add({
                        'uid': uid,
                        'name': myName,
                        'content': val.trim(),
                        'timestamp': FieldValue.serverTimestamp(),
                      });
                      _statusCtrl.clear();
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send, color: Colors.grey),
                  onPressed: () async {
                    final val = _statusCtrl.text.trim();
                    if (val.isEmpty) return;
                    await FirebaseFirestore.instance.collection('users').doc(uid).update({'status': val});
                    await FirebaseFirestore.instance.collection('feeds').add({
                      'uid': uid,
                      'name': myName,
                      'content': val,
                      'timestamp': FieldValue.serverTimestamp(),
                    });
                    _statusCtrl.clear();
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            tileColor: Colors.white,
            leading: const Icon(Icons.campaign, color: bbmBlue, size: 26),
            title: Text(myStatus, style: const TextStyle(fontWeight: FontWeight.w500)),
            subtitle: const Text('Status', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          const Divider(height: 1),
          ListTile(
            tileColor: Colors.white,
            leading: const Icon(Icons.public, color: bbmBlue, size: 26),
            title: Text('🇮🇩 $timeNow GMT+07:00', style: const TextStyle(fontWeight: FontWeight.w500)),
            subtitle: Text(_tr('Lokasi/Zona Waktu', 'Location/Time Zone'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          const Divider(height: 1),
          ListTile(
            tileColor: Colors.white,
            leading: const Icon(Icons.grid_view_rounded, color: bbmBlue, size: 26),
            title: SelectableText(myPin, style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
            subtitle: const Text('PIN BBM', style: TextStyle(fontSize: 12, color: Colors.grey)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.copy, color: Colors.grey, size: 20),
                  tooltip: _tr('Salin PIN', 'Copy PIN'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: myPin));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_tr('PIN disalin', 'PIN copied')}: $myPin')));
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.share, color: Colors.grey, size: 20),
                  tooltip: 'QR PIN',
                  onPressed: () => _showQrPinDialog(myName, myPin),
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xFFEEEEEE),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(_tr('Umpan', 'Feeds'), style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.bold)),
          ),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('feeds').orderBy('timestamp', descending: true).limit(15).snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox.shrink();
              final myFeeds = snap.data!.docs.where((d) => (d.data() as Map<String, dynamic>)['name'] == myName).toList();
              if (myFeeds.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_tr('Belum ada pembaruan umpan.', 'No feed updates yet.'), style: const TextStyle(color: Colors.grey, fontSize: 12)),
                );
              }
              return Column(
                children: myFeeds.map((doc) {
                  final f = doc.data() as Map<String, dynamic>;
                  return Column(
                    children: [
                      ListTile(
                        tileColor: Colors.white,
                        dense: true,
                        title: RichText(
                          text: TextSpan(
                            style: const TextStyle(color: Colors.black87, fontSize: 13),
                            children: [
                              TextSpan(text: '$myName ', style: const TextStyle(fontWeight: FontWeight.bold)),
                              TextSpan(text: f['content'] ?? ''),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                    ],
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class RealChatRoom extends StatefulWidget {
  final String myUid;
  final String friendUid;
  final String friendName;
  final String friendStatus;

  const RealChatRoom({
    super.key,
    required this.myUid,
    required this.friendUid,
    required this.friendName,
    required this.friendStatus,
  });

  @override
  State<RealChatRoom> createState() => _RealChatRoomState();
}

class _RealChatRoomState extends State<RealChatRoom> {
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showEmoticons = false;
  bool _hasText = false;
  String? _lastPingId;
  int _lastMsgCount = 0;
  Map<String, dynamic>? _quotedMsg;

  final List<String> _bbmEmoticons = [
    '😀', '😁', '😂', '🤣', '😉', '😊', '😍', '😘',
    '😜', '😝', '😎', '😢', '😭', '😡', '😱', '😴',
    '👍', '👎', '👌', '🙏', '✌️', '💪', '❤️', '💔',
    '🔥', '✨', '🎉', '☕', '🍔', '🚗', '💤', '💯',
  ];

  bool get _isId => View.of(context).platformDispatcher.locale.languageCode == 'id';

  String _tr(String idText, String enText) => _isId ? idText : enText;

  @override
  void initState() {
    super.initState();
    _msgCtrl.addListener(() {
      final has = _msgCtrl.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
      _setTyping(has);
    });
  }

  Future<void> _setTyping(bool typing) async {
    await FirebaseFirestore.instance.collection('chats').doc(chatRoomId).set({
      'typing_${widget.myUid}': typing,
    }, SetOptions(merge: true));
  }

  @override
  void dispose() {
    _setTyping(false);
    _scrollCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }
  void _scrollToBottom() {
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  void _triggerPingEffect() {
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
  }

  String _formatTime(Timestamp? ts) {
    if (ts == null) return '';
    final dt = ts.toDate();
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get chatRoomId {
    final ids = [widget.myUid, widget.friendUid]..sort();
    return ids.join('_');
  }

  Future<void> _send(String text, {bool isPing = false}) async {
    if (text.trim().isEmpty) return;
    final replyPreview = _quotedMsg?['text'];
    _msgCtrl.clear();
    setState(() => _quotedMsg = null);
    if (isPing) _triggerPingEffect();
    await FirebaseFirestore.instance.collection('chats').doc(chatRoomId).collection('messages').add({
      'senderId': widget.myUid,
      'text': text.trim(),
      'isPing': isPing,
      'read': false,
      'retracted': false,
      'edited': false,
      'quote': replyPreview,
      'timestamp': FieldValue.serverTimestamp(),
    });
    Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
  }

  void _showCallDialog(String type) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0088CC),
        title: Text('$type BBM', style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(radius: 36, backgroundColor: Colors.white24, child: Icon(Icons.person, size: 42, color: Colors.white)),
            const SizedBox(height: 12),
            Text('${_tr('Memanggil', 'Calling')} ${widget.friendName}...', style: const TextStyle(color: Colors.white, fontSize: 16)),
          ],
        ),
        actions: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.call_end, color: Colors.white),
            label: Text(_tr('Tutup', 'End'), style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showMessageMenu(DocumentSnapshot doc, Map<String, dynamic> m, bool isMe) {
    final bool isRetracted = m['retracted'] ?? false;
    showDialog(
      context: context,
      builder: (_) => SimpleDialog(
        title: Text(_tr('Pesan', 'Message'), style: const TextStyle(fontWeight: FontWeight.bold)),
        children: [
          if (isMe && !isRetracted)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                doc.reference.update({
                  'retracted': true,
                  'text': _tr('Pesan ditarik', 'Message retracted'),
                });
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Tarik Pesan', 'Retract'))),
            ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(context);
              doc.reference.delete();
            },
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Hapus', 'Delete'))),
          ),
          if (isMe && !isRetracted && !(m['isPing'] ?? false))
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                final editCtrl = TextEditingController(text: m['text'] ?? '');
                showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text(_tr('Edit Pesan', 'Edit Message')),
                    content: TextField(controller: editCtrl, autofocus: true),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: Text(_tr('Batal', 'Cancel'))),
                      ElevatedButton(
                        onPressed: () {
                          if (editCtrl.text.trim().isNotEmpty) {
                            doc.reference.update({'text': editCtrl.text.trim(), 'edited': true});
                          }
                          Navigator.pop(context);
                        },
                        child: Text(_tr('Simpan', 'Save')),
                      ),
                    ],
                  ),
                );
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Edit', 'Edit'))),
            ),
          if (!isRetracted)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                Clipboard.setData(ClipboardData(text: m['text'] ?? ''));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_tr('Teks disalin', 'Copied'))));
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Salin', 'Copy'))),
            ),
          if (!isRetracted)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                setState(() => _quotedMsg = m);
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Kutip', 'Quote'))),
            ),
          if (!isRetracted)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(context);
                _showForwardDialog(m['text'] ?? '');
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_tr('Teruskan', 'Forward'))),
            ),
        ],
      ),
    );
  }

  void _showForwardDialog(String textToForward) async {
    final userDoc = await FirebaseFirestore.instance.collection('users').doc(widget.myUid).get();
    final List contacts = (userDoc.data() as Map<String, dynamic>)['contacts'] ?? [];
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(_tr('Teruskan ke...', 'Forward to...')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: contacts.length,
            itemBuilder: (_, idx) {
              final fUid = contacts[idx];
              return FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance.collection('users').doc(fUid).get(),
                builder: (_, snap) {
                  if (!snap.hasData) return const SizedBox.shrink();
                  final name = (snap.data!.data() as Map<String, dynamic>)['name'] ?? '';
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text(name),
                    onTap: () async {
                      Navigator.pop(context);
                      final ids = [widget.myUid, fUid]..sort();
                      await FirebaseFirestore.instance.collection('chats').doc(ids.join('_')).collection('messages').add({
                        'senderId': widget.myUid,
                        'text': textToForward,
                        'isPing': false,
                        'read': false,
                        'retracted': false,
                        'edited': false,
                        'timestamp': FieldValue.serverTimestamp(),
                      });
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_tr('Diteruskan ke', 'Forwarded to')} $name')));
                      }
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    const Color bbmBlue = Color(0xFF0088CC);
    return Scaffold(
      backgroundColor: const Color(0xFFEDEDED),
      appBar: AppBar(
        backgroundColor: bbmBlue,
        iconTheme: const IconThemeData(color: Colors.white),
        title: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('chats').doc(chatRoomId).snapshots(),
          builder: (context, roomSnap) {
            bool isFriendTyping = false;
            if (roomSnap.hasData && roomSnap.data!.exists) {
              final rData = roomSnap.data!.data() as Map<String, dynamic>;
              isFriendTyping = rData['typing_${widget.friendUid}'] == true;
            }
                        return InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => FriendProfileScreen(
                    friendUid: widget.friendUid,
                    friendName: widget.friendName,
                    friendStatus: widget.friendStatus,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.friendName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(
                    isFriendTyping ? _tr('sedang menulis pesan...', 'writing a message...') : widget.friendStatus,
                    style: TextStyle(
                      color: isFriendTyping ? Colors.white : Colors.white70,
                      fontSize: 11,
                      fontStyle: isFriendTyping ? FontStyle.italic : FontStyle.normal,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            );
          },
        ),
        actions: [
          IconButton(icon: const Icon(Icons.videocam, color: Colors.white), tooltip: 'Video Call', onPressed: () => _showCallDialog('Video Call')),
          IconButton(icon: const Icon(Icons.call, color: Colors.white), tooltip: 'Voice Call', onPressed: () => _showCallDialog('Voice Call')),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            onSelected: (val) {
              if (val == 'ping') _send('PING!!!', isPing: true);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'ping',
                child: Row(
                  children: [
                    Icon(Icons.radio_button_checked, color: Colors.red, size: 18),
                    SizedBox(width: 8),
                    Text('PING!!!', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('chats').doc(chatRoomId).collection('messages').orderBy('timestamp', descending: false).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;

                if (docs.length != _lastMsgCount) {
                  _lastMsgCount = docs.length;
                  WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
                }

                if (docs.isNotEmpty) {
                  final lastDoc = docs.last;
                  final lastData = lastDoc.data() as Map<String, dynamic>;
                  if (lastData['isPing'] == true && lastData['senderId'] != widget.myUid && _lastPingId != lastDoc.id) {
                    _lastPingId = lastDoc.id;
                    WidgetsBinding.instance.addPostFrameCallback((_) => _triggerPingEffect());
                  }
                }

                return ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.all(10),
                  itemCount: docs.length,
                  itemBuilder: (_, i) {
                    final doc = docs[i];
                    final m = doc.data() as Map<String, dynamic>;
                    final isMe = m['senderId'] == widget.myUid;
                    final isPing = m['isPing'] ?? false;
                    final isRead = m['read'] ?? false;
                    final isRetracted = m['retracted'] ?? false;
                    final isEdited = m['edited'] ?? false;
                    final String? quote = m['quote'];
                    final String timeStr = _formatTime(m['timestamp'] as Timestamp?);

                    if (!isMe && !isRead) doc.reference.update({'read': true});

                    return GestureDetector(
                      onLongPress: () => _showMessageMenu(doc, m, isMe),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                          children: [
                            if (timeStr.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(left: isMe ? 0 : 42, right: 4, bottom: 2),
                                child: Text(timeStr, style: const TextStyle(color: Colors.grey, fontSize: 10)),
                              ),
                            Row(
                              mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (!isMe) ...[
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor: Colors.grey.shade500,
                                    child: Text(widget.friendName.isNotEmpty ? widget.friendName[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white, fontSize: 13)),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                if (isPing && !isRetracted)
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                                    decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(3)),
                                    child: const Text('!', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                                  ),
                                Container(
                                  constraints: const BoxConstraints(maxWidth: 250),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isRetracted ? Colors.grey.shade300 : (isMe ? bbmBlue : const Color(0xFFDCDCDC)),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (quote != null && !isRetracted)
                                        Container(
                                          margin: const EdgeInsets.only(bottom: 4),
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(4)),
                                          child: Text(quote, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: isMe ? Colors.white70 : Colors.black54, fontSize: 11, fontStyle: FontStyle.italic)),
                                        ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isMe && !isRetracted)
                                            Container(
                                              width: 18,
                                              height: 18,
                                              margin: const EdgeInsets.only(right: 8),
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isRead ? const Color(0xFF7CB342) : const Color(0xFF005B7F),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Text(
                                                isRead ? 'R' : 'D',
                                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                              ),
                                            )
                                          else if (!isMe && !isRetracted && !isPing)
                                            const Padding(
                                              padding: EdgeInsets.only(right: 6),
                                              child: Icon(Icons.circle, size: 7, color: Colors.grey),
                                            ),
                                          if (isPing && !isRetracted)
                                            const Icon(Icons.radio_button_checked, color: Colors.red, size: 16),
                                          if (isPing && !isRetracted) const SizedBox(width: 4),
                                          
                                          Flexible(
                                            child: Text(
                                              isEdited && !isRetracted ? '${m['text']} (${_tr('diedit', 'edited')})' : (m['text'] ?? ''),
                                              style: TextStyle(
                                                color: isRetracted ? Colors.black54 : (isMe && !isPing ? Colors.white : Colors.black87),
                                                fontWeight: isPing && !isRetracted ? FontWeight.bold : FontWeight.normal,
                                                fontStyle: isRetracted ? FontStyle.italic : FontStyle.normal,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (_quotedMsg != null)
            Container(
              color: Colors.grey.shade200,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.reply, size: 16, color: bbmBlue),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_quotedMsg!['text'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                  IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => _quotedMsg = null)),
                ],
              ),
            ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _msgCtrl,
                        decoration: InputDecoration(hintText: _tr('Masukkan pesan', 'Enter a message'), border: InputBorder.none, isDense: true),
                        onTap: () {
                          if (_showEmoticons) setState(() => _showEmoticons = false);
                          Future.delayed(const Duration(milliseconds: 200), _scrollToBottom);
                        },
                        onSubmitted: _send,
                      ),
                    ),
                    IconButton(
                      icon: Icon(_showEmoticons ? Icons.keyboard : Icons.emoji_emotions_outlined, color: Colors.grey),
                      onPressed: () {
                        setState(() => _showEmoticons = !_showEmoticons);
                        Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
                      },
                    ),
                    IconButton(
                      icon: Icon(_hasText ? Icons.send : Icons.mic, color: _hasText ? bbmBlue : Colors.grey),
                      onPressed: () {
                        if (_hasText) {
                          _send(_msgCtrl.text);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_tr('Catatan suara siap digunakan', 'Voice note ready'))));
                        }
                      },
                    ),
                  ],
                ),
                const Divider(height: 1),
                                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    IconButton(icon: const Icon(Icons.timer_outlined, color: Colors.grey, size: 26), tooltip: _tr('Pesan Berwaktu', 'Timed Message'), onPressed: () {}),
                    IconButton(icon: const Icon(Icons.image_outlined, color: Colors.grey, size: 26), tooltip: _tr('Galeri', 'Gallery'), onPressed: () {}),
                    IconButton(icon: const Icon(Icons.camera_alt_outlined, color: Colors.grey, size: 26), tooltip: _tr('Kamera', 'Camera'), onPressed: () {}),
                    IconButton(icon: const Icon(Icons.gif_box_outlined, color: Colors.grey, size: 28), tooltip: 'GIF', onPressed: () {}),
                    IconButton(icon: const Icon(Icons.note_add_outlined, color: Colors.grey, size: 26), tooltip: _tr('Lampirkan File', 'Attach File'), onPressed: () {}),
                    IconButton(icon: const Icon(Icons.location_on_outlined, color: Colors.grey, size: 26), tooltip: _tr('Lokasi', 'Location'), onPressed: () {}),
                  ],
                ),
              ],
            ),
          ),
          if (_showEmoticons)
            Container(
              height: 190,
              color: const Color(0xFFF4F4F4),
              child: GridView.builder(
                padding: const EdgeInsets.all(8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
                itemCount: _bbmEmoticons.length,
                itemBuilder: (_, idx) => InkWell(
                  onTap: () => _msgCtrl.text += _bbmEmoticons[idx],
                  child: Center(child: Text(_bbmEmoticons[idx], style: const TextStyle(fontSize: 24))),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
class FriendProfileScreen extends StatelessWidget {
  final String friendUid;
  final String friendName;
  final String friendStatus;

  const FriendProfileScreen({
    super.key,
    required this.friendUid,
    required this.friendName,
    required this.friendStatus,
  });

  @override
  Widget build(BuildContext context) {
    const Color bbmBlue = Color(0xFF0088CC);
    final bool isId = View.of(context).platformDispatcher.locale.languageCode == 'id';
    String tr(String idText, String enText) => isId ? idText : enText;
    final now = DateTime.now();
    final timeNow = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(friendUid).snapshots(),
      builder: (context, snap) {
        final data = (snap.hasData && snap.data!.exists) ? snap.data!.data() as Map<String, dynamic> : {};
        final name = data['name'] ?? friendName;
        final status = data['status'] ?? friendStatus;
        final pin = data['pin'] ?? '--------';

        return Scaffold(
          backgroundColor: const Color(0xFFEEEEEE),
          appBar: AppBar(
            backgroundColor: bbmBlue,
            elevation: 0,
            iconTheme: const IconThemeData(color: Colors.white),
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: bbmBlue,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  child: Column(
                    children: [
                      bbmAvatar(name, data['photo'], radius: 42, fontSize: 36),
                      const SizedBox(height: 12),
                      Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(data['availability'] ?? tr('Ada', 'Available'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ],
                  ),
                ),
                ListTile(
                  tileColor: Colors.white,
                  leading: const Icon(Icons.campaign, color: bbmBlue, size: 26),
                  title: Text(status, style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: const Text('Status', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ),
                const Divider(height: 1),
                ListTile(
                  tileColor: Colors.white,
                  leading: const Icon(Icons.public, color: bbmBlue, size: 26),
                  title: Text('🇮🇩 $timeNow GMT+07:00', style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text(tr('Lokasi/Zona Waktu', 'Location/Time Zone'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ),
                const Divider(height: 1),
                ListTile(
                  tileColor: Colors.white,
                  leading: const Icon(Icons.grid_view_rounded, color: bbmBlue, size: 26),
                  title: SelectableText(pin, style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
                  subtitle: const Text('PIN BBM', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy, color: Colors.grey, size: 20),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: pin));
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('PIN disalin', 'PIN copied')}: $pin')));
                    },
                  ),
                ),
                Container(
                  color: const Color(0xFFEEEEEE),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Text(tr('Umpan', 'Feeds'), style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.bold)),
                ),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('feeds').orderBy('timestamp', descending: true).limit(15).snapshots(),
                  builder: (context, fSnap) {
                    if (!fSnap.hasData) return const SizedBox.shrink();
                    final friendFeeds = fSnap.data!.docs.where((d) => (d.data() as Map<String, dynamic>)['name'] == name).toList();
                    if (friendFeeds.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tr('Belum ada pembaruan umpan.', 'No feed updates yet.'), style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      );
                    }
                    return Column(
                      children: friendFeeds.map((doc) {
                        final f = doc.data() as Map<String, dynamic>;
                        return Column(
                          children: [
                            ListTile(
                              tileColor: Colors.white,
                              dense: true,
                              title: RichText(
                                text: TextSpan(
                                  style: const TextStyle(color: Colors.black87, fontSize: 13),
                                  children: [
                                    TextSpan(text: '$name ', style: const TextStyle(fontWeight: FontWeight.bold)),
                                    TextSpan(text: f['content'] ?? ''),
                                  ],
                                ),
                              ),
                            ),
                            const Divider(height: 1),
                          ],
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
