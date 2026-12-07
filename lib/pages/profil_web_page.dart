import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:math' as math;
import 'edit_profile_page.dart';

import '../service/auth_service.dart';
import '../widgets/moderation/account_deletion_dialog.dart';
import '../widgets/web_app_bar.dart';

class ProfileWebPage extends StatefulWidget {
  const ProfileWebPage({super.key});

  @override
  State<ProfileWebPage> createState() => _ProfileWebPageState();
}

class _ProfileWebPageState extends State<ProfileWebPage>
    with TickerProviderStateMixin {
  late AnimationController _borderController;
  late AnimationController _fadeController;
  late AnimationController _slideController;
  String? _streamUid;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userStream;

  void _ensureUserStream(String uid) {
    if (_streamUid == uid && _userStream != null) return;
    _streamUid = uid;
    _userStream =
        FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
  }

  void _onWebNavSelected(int index, BuildContext context) {
    switch (index) {
      case 0:
        Navigator.pushNamed(context, '/home');
        break;
      case 1:
        Navigator.pushNamed(context, '/list');
        break;
      case 2:
        Navigator.pushNamed(context, '/schedule');
        break;
      case 3:
        Navigator.pushNamed(context, '/ongoing');
        break;
      case 4:
        Navigator.pushNamed(context, '/genre');
        break;
      case 5:
        Navigator.pushNamed(context, '/search');
        break;
      case 6:
        Navigator.pushNamed(context, '/notifications');
        break;
      case 7:
        Navigator.pushNamed(context, '/history');
        break;
      default:
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    _borderController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _fadeController.forward();
    _slideController.forward();
  }

  @override
  void dispose() {
    _borderController.dispose();
    _fadeController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final screenWidth = MediaQuery.of(context).size.width;

    if (user == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0B0D13),
        body: Center(child: Text("Not logged in", style: TextStyle(color: Colors.white))),
      );
    }

    _ensureUserStream(user.uid);
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _userStream,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFFF6B35)));
          }

          final userData = snapshot.data!.data() ?? {};
          
          String? photoUrl = (userData['photoUrl'] ?? user.photoURL)?.toString().trim();
          String? optimizedPhotoUrl;
          if (photoUrl != null && photoUrl.isNotEmpty) {
            final isGooglePhoto = photoUrl.contains('googleusercontent.com');
            optimizedPhotoUrl = (isGooglePhoto && !photoUrl.contains('?'))
                ? "$photoUrl?sz=256"
                : photoUrl;
          }

          String displayName = userData['displayName'] ?? user.displayName ?? 'Otaku';
          String username = userData['username'] ?? '';
          String bio = userData['bio'] ?? '';

          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: WebAppBar(
                  selectedIndex: -1,
                  onSelected: (index) => _onWebNavSelected(index, context),
                ),
              ),
              SliverToBoxAdapter(
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF17131E), Color(0xFF0B0D13)],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: screenWidth > 1200 ? 200 : 24,
                      vertical: 40,
                    ),
                    child: FadeTransition(
                      opacity: _fadeController,
                      child: Column(
                        children: [
                          // Header Section with Profile Picture
                          SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, -0.3),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: _slideController,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                            child: _buildProfileHeader(optimizedPhotoUrl, displayName, user.email ?? 'email@example.com'),
                          ),

                          const SizedBox(height: 60),

                          // Profile Information Cards
                          SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.3),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: _slideController,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                            child: _buildProfileInfo(displayName, username, bio, user.email),
                          ),

                          const SizedBox(height: 50),

                          // Action Buttons
                          SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.5),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: _slideController,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                            child: _buildActionButtons(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
      ),
    );
  }

  Widget _buildProfileHeader(String? photoUrl, String displayName, String email) {
    return Column(
      children: [
        // Animated Profile Picture
        Center(
          child: AnimatedBuilder(
            animation: _borderController,
            builder: (context, child) {
              return Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    startAngle: 0.0,
                    endAngle: 2 * math.pi,
                    colors: const [
                      Color(0xFFD93829),
                      Color(0xFFE54B3C),
                      Color(0xFFD93829),
                      Color(0xFF8B0000),
                      Color(0xFFD93829),
                    ],
                    transform: GradientRotation(
                      2 * math.pi * _borderController.value,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFD93829).withOpacity(0.3),
                      spreadRadius: 2,
                      blurRadius: 20,
                      offset: const Offset(0, 0),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF131620),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: ClipOval(
                        child:
                            photoUrl != null
                                ? CachedNetworkImage(
                                  imageUrl: photoUrl,
                                  width: 140,
                                  height: 140,
                                  fit: BoxFit.cover,
                                  placeholder:
                                      (context, url) => Container(
                                        width: 140,
                                        height: 140,
                                        color: const Color(0xFF272E42),
                                        child: const Center(
                                          child: CircularProgressIndicator(
                                            color: Color(0xFFD93829),
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                  errorWidget:
                                      (context, url, error) => Container(
                                        width: 140,
                                        height: 140,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF272E42),
                                        ),
                                        child: const Icon(
                                          Icons.person,
                                          size: 60,
                                          color: Color(0xFFD93829),
                                        ),
                                      ),
                                )
                                : Container(
                                  width: 140,
                                  height: 140,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF272E42),
                                  ),
                                  child: const Icon(
                                    Icons.person,
                                    size: 60,
                                    color: Color(0xFFD93829),
                                  ),
                                ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 30),

        // User Name
        Text(
          displayName,
          style: GoogleFonts.poppins(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            letterSpacing: -0.5,
          ),
        ),

        const SizedBox(height: 8),

        // User Email
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF131620),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFD93829).withOpacity(0.3),
              width: 1,
            ),
          ),
          child: Text(
            email,
            style: GoogleFonts.poppins(
              fontSize: 14,
              color: const Color(0xFFA6ADBB),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProfileInfo(String displayName, String username, String bio, String? email) {
    return Column(
      children: [
        _buildInfoCard(
          icon: Icons.person_outline_rounded,
          title: 'Display Name',
          value: displayName,
        ),
        const SizedBox(height: 16),
        _buildInfoCard(
          icon: Icons.alternate_email,
          title: 'Username',
          value: username.isNotEmpty ? '@$username' : 'Belum diatur',
        ),
        const SizedBox(height: 16),
        _buildInfoCard(
          icon: Icons.email_outlined,
          title: 'Email Address',
          value: email ?? 'No Email',
        ),
        if (bio.isNotEmpty) ...[
          const SizedBox(height: 16),
          _buildInfoCard(
            icon: Icons.info_outline,
            title: 'Bio',
            value: bio,
          ),
        ]
      ],
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String value,
    bool? isVerified,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF131620),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF272E42), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFD93829).withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFFD93829), size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    color: const Color(0xFFA6ADBB),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        value,
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isVerified != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isVerified
                                  ? const Color(0xFF4CAF50).withOpacity(0.2)
                                  : const Color(0xFFFFC107).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isVerified ? 'Verified' : 'Pending',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color:
                                isVerified
                                    ? const Color(0xFF4CAF50)
                                    : const Color(0xFFFFC107),
                            fontWeight: FontWeight.w600,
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
    );
  }

  Widget _buildActionButtons(BuildContext context) {
    return Column(
      children: [
        // Edit Profile Button
        Container(
          width: double.infinity,
          height: 56,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFD93829), Color(0xFFB82C20)],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD93829).withValues(alpha: 0.3),
                spreadRadius: 1,
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const EditProfilePage()),
              );
            },
            icon: const Icon(
              Icons.edit,
              color: Colors.white,
              size: 20,
            ),
            label: Text(
              'Edit Profil',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        
        // Logout Button
        Container(
          width: double.infinity,
          height: 56,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFD93829), Color(0xFF8B0000)],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD93829).withOpacity(0.3),
                spreadRadius: 1,
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ElevatedButton.icon(
            onPressed: () => _showLogoutDialog(context),
            icon: const Icon(
              Icons.logout_rounded,
              color: Colors.white,
              size: 20,
            ),
            label: Text(
              'Logout',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: OutlinedButton.icon(
            onPressed: () => AccountDeletionDialog.show(context),
            icon: const Icon(
              Icons.delete_forever_outlined,
              color: Color(0xFFFF6B6B),
              size: 20,
            ),
            label: Text(
              'Hapus Akun',
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFFF6B6B),
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                color: const Color(0xFFD93829).withOpacity(0.55),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF131620),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF272E42), width: 1),
          ),
          title: Row(
            children: [
              Icon(
                Icons.logout_rounded,
                color: const Color(0xFFD93829),
                size: 28,
              ),
              const SizedBox(width: 12),
              Text(
                'Confirm Logout',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to logout from your account?',
            style: GoogleFonts.poppins(
              color: const Color(0xFFA6ADBB),
              fontSize: 16,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.poppins(
                  color: const Color(0xFFA6ADBB),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await AuthService().signOut();
                if (!context.mounted) return;
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/',
                  (route) => false,
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD93829),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Logout',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
