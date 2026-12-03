import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../service/user_service.dart';
import 'public_profile_page.dart';

class UserSearchPage extends StatefulWidget {
  const UserSearchPage({super.key});

  @override
  State<UserSearchPage> createState() => _UserSearchPageState();
}

class _UserSearchPageState extends State<UserSearchPage> {
  final _searchCtrl = TextEditingController();
  final _userService = UserService();
  
  List<Map<String, dynamic>> _results = [];
  final Set<String> _sentRequestUids = {};
  bool _isLoading = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }

    setState(() => _isLoading = true);
    
    try {
      final results = await _userService.searchUsers(query);
      if (!mounted) return;
      setState(() => _results = results);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mencari user: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      appBar: AppBar(
        backgroundColor: const Color(0xFF131620),
        title: Text(
          'Cari Pengguna',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
        ),
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          Expanded(child: _buildResults()),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      color: const Color(0xFF131620),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1B202E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey[850]!),
        ),
        child: TextField(
          controller: _searchCtrl,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Cari username...',
            hintStyle: TextStyle(color: Colors.grey[600]),
            prefixIcon: Icon(Icons.person_search_rounded, color: Colors.grey[500]),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear_rounded, color: Colors.grey[500]),
                    onPressed: () {
                      _searchCtrl.clear();
                      _searchUsers('');
                    },
                  )
                : null,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          onChanged: (val) {
            setState(() {}); // Untuk trigger suffix icon (clear)
          },
          onSubmitted: _searchUsers,
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFE54B3C)),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline_rounded, size: 64, color: Colors.grey[800]),
            const SizedBox(height: 16),
            Text(
              _searchCtrl.text.isEmpty
                  ? 'Ketik username untuk mulai mencari'
                  : 'Pengguna tidak ditemukan',
              style: TextStyle(color: Colors.grey[500]),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final user = _results[index];
        final uid = (user['uid'] ?? '').toString();
        final rawName = (user['displayName'] ?? '').toString().trim();
        final name = rawName.isEmpty ? 'Anonim' : rawName;
        final initial = name[0].toUpperCase();
        final username = (user['username'] ?? 'unknown').toString();
        final photo = (user['photoUrl'] ?? '').toString();
        final currentUid = FirebaseAuth.instance.currentUser?.uid;
        final isSelf = uid.isNotEmpty && uid == currentUid;
        final alreadySent = _sentRequestUids.contains(uid);

        return Card(
          color: const Color(0xFF131620),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.grey[900]!),
          ),
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            onTap: uid.isEmpty
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PublicProfilePage(userId: uid),
                      ),
                    );
                  },
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: Colors.grey[800],
              backgroundImage: photo.isNotEmpty ? NetworkImage(photo) : null,
              child: photo.isEmpty
                  ? Text(
                      initial,
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    )
                  : null,
            ),
            title: Text(
              name,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              '@$username',
              style: TextStyle(color: Colors.grey[400]),
            ),
            trailing: isSelf || uid.isEmpty
                ? null
                : IconButton(
                    icon: Icon(
                      alreadySent
                          ? Icons.check_circle_rounded
                          : Icons.person_add_rounded,
                      color: alreadySent
                          ? Colors.green
                          : const Color(0xFFE54B3C),
                    ),
                    onPressed: alreadySent
                        ? null
                        : () async {
                            if (currentUid == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Masuk terlebih dahulu untuk menambahkan teman.',
                                  ),
                                ),
                              );
                              return;
                            }
                            try {
                              await _userService.sendFriendRequest(
                                currentUid,
                                uid,
                              );
                              if (!context.mounted) return;
                              setState(() => _sentRequestUids.add(uid));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Permintaan teman dikirim ke @$username',
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Gagal mengirim permintaan: $e'),
                                ),
                              );
                            }
                          },
                  ),
          ),
        );
      },
    );
  }
}
