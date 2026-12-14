import 'package:flutter/material.dart';
import '../service/auth_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'privacy_policy_page.dart';

class WelcomeAndLoginAndroidPage extends StatefulWidget {
  const WelcomeAndLoginAndroidPage({
    super.key,
    this.authService,
    this.initialShowLogin = false,
  });

  final AuthService? authService;
  final bool initialShowLogin;

  @override
  State<WelcomeAndLoginAndroidPage> createState() =>
      _WelcomeAndLoginAndroidPageState();
}

class _WelcomeAndLoginAndroidPageState extends State<WelcomeAndLoginAndroidPage>
    with TickerProviderStateMixin {
  // Welcome animation
  late AnimationController _welcomeController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  // Onboarding
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _isAnimating = false;
  late AnimationController _onboardingAnimController;
  late Animation<double> _imageOpacity;
  late Animation<Offset> _imageOffset;
  late Animation<double> _textOpacity;
  late Animation<Offset> _textOffset;
  bool _showOnboarding = false;
  late bool _showLogin = widget.initialShowLogin;
  bool _hasStartedOnboarding = false;

  late final AuthService _authService = widget.authService ?? AuthService();

  bool _isLoading = false;
  String? _statusMessage;

  final List<Map<String, dynamic>> onboardingData = [
    {
      'image': 'assets/images/h2.png',
      'title': 'Fitur Canggih, Nonton Makin Seru!',
      'description':
          'Temukan anime favoritmu dengan cepat dan mudah. Rasakan sensasi baru nonton anime bareng Nimexx!',
      'descOnTop': true,
    },
    {
      'image': 'assets/images/h3.png',
      'title': 'Grafis Ultra, Kualitas Anak Sultan!',
      'description':
          'Gabungkan kualitas gambar terbaik dan pengalaman nonton yang halus banget. Nikmati episode favorit dengan kualitas sinematik tinggi!',
      'descOnTop': false,
    },
    {
      'image': 'assets/images/h4.png',
      'title': 'Simpan Anime',
      'description':
          'Simpan anime favoritmu dan akses dengan cepat di menu Favorit. Kamu nggak perlu cari-cari lagi!',
      'descOnTop': true,
    },
  ];

  @override
  void initState() {
    super.initState();

    _welcomeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _welcomeController,
      curve: Curves.easeInOut,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _welcomeController, curve: Curves.easeOut),
    );

    _welcomeController.forward();

    _onboardingAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _setupOnboardingAnimations();

    _pageController.addListener(() {
      final newPage = _pageController.page?.round() ?? _currentPage;
      if (!_isAnimating && newPage != _currentPage) {
        setState(() => _currentPage = newPage);
        _onboardingAnimController.reset();
        _onboardingAnimController.forward();
      }
    });
  }

  void _setupOnboardingAnimations() {
    const curve = Curves.easeOutQuart;

    _imageOpacity = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _onboardingAnimController,
        curve: const Interval(0.0, 0.5, curve: curve),
      ),
    );
    _imageOffset = Tween<Offset>(
      begin: const Offset(0.2, 0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _onboardingAnimController,
        curve: const Interval(0.0, 0.5, curve: curve),
      ),
    );
    _textOpacity = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _onboardingAnimController,
        curve: const Interval(0.3, 1.0, curve: curve),
      ),
    );
    _textOffset = Tween<Offset>(
      begin: const Offset(0, 0.1),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _onboardingAnimController,
        curve: const Interval(0.3, 1.0, curve: curve),
      ),
    );
  }

  Future<void> _nextPage() async {
    if (_isAnimating) return;
    _isAnimating = true;
    await _onboardingAnimController.reverse();

    if (_currentPage < onboardingData.length - 1) {
      setState(() => _currentPage += 1);
      await _pageController.nextPage(
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOutCubic,
      );
      await _onboardingAnimController.forward();
    } else {
      setState(() => _showLogin = true);
    }

    _isAnimating = false;
  }

  void _startOnboarding() {
    if (_hasStartedOnboarding) return;
    _hasStartedOnboarding = true;
    setState(() => _showOnboarding = true);
    Future.delayed(const Duration(milliseconds: 100), () {
      _onboardingAnimController.forward();
    });
  }

  @override
  void dispose() {
    _welcomeController.dispose();
    _onboardingAnimController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      body: Stack(
        children: [
          Positioned(
            top: -120,
            right: -80,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFD93829).withValues(alpha: 0.14),
              ),
            ),
          ),
          _showLogin
              ? _buildLoginPage()
              : _showOnboarding
              ? _buildOnboardingContent()
              : _buildWelcomeContent(),
        ],
      ),
    );
  }

  Widget _buildWelcomeContent() {
    return SafeArea(
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset('assets/images/wibu.png', height: 300),
                  const SizedBox(height: 32),
                  const Text(
                    'Siap Menjelajahi Dunia Anime?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFF4F5F7),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Sebelum mulai menonton, kenalan singkat\ndengan fitur utama Nimexx.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Color(0xFFA6ADBB)),
                  ),
                  const SizedBox(height: 40),
                  ElevatedButton(
                    onPressed: _startOnboarding,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD93829),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 40,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Ayo Mulai',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOnboardingContent() {
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: onboardingData.length,
            physics: const BouncingScrollPhysics(),
            itemBuilder: (context, index) {
              final item = onboardingData[index];
              final descOnTop = item['descOnTop'] as bool;
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children:
                              descOnTop
                                  ? [
                                    _buildAnimatedText(item),
                                    const SizedBox(height: 32),
                                    _buildAnimatedImage(item),
                                  ]
                                  : [
                                    _buildAnimatedImage(item),
                                    const SizedBox(height: 32),
                                    _buildAnimatedText(item),
                                  ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        _buildDotIndicator(),
        _buildNextButton(),
      ],
    );
  }

  Widget _buildDotIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(onboardingData.length, (index) {
          final isActive = _currentPage == index;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            margin: const EdgeInsets.symmetric(horizontal: 6),
            width: isActive ? 24 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: isActive ? const Color(0xFFE54B3C) : const Color(0xFF5E6780),
              borderRadius: BorderRadius.circular(12),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildNextButton() {
    final isLastPage = _currentPage == onboardingData.length - 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 32, top: 16),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 250),
        scale: isLastPage ? 1.1 : 1.0,
        child: GestureDetector(
          onTap: _nextPage,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFD93829),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFD93829).withValues(alpha: 0.42),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: const Icon(
              Icons.arrow_forward,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedImage(Map<String, dynamic> item) {
    return AnimatedBuilder(
      animation: _onboardingAnimController,
      builder: (_, __) {
        return Opacity(
          opacity: _imageOpacity.value,
          child: SlideTransition(
            position: _imageOffset,
            child: Image.asset(
              item['image'] as String,
              height: 280,
              fit: BoxFit.contain,
            ),
          ),
        );
      },
    );
  }

  Widget _buildAnimatedText(Map<String, dynamic> item) {
    return AnimatedBuilder(
      animation: _onboardingAnimController,
      builder: (_, __) {
        return Opacity(
          opacity: _textOpacity.value,
          child: SlideTransition(
            position: _textOffset,
            child: Column(
              children: [
                Text(
                  item['title'] as String,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 24,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    item['description'] as String,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    dynamic user;
    String? errMsg;
    try {
      user = await _authService.signInWithGoogle();
      errMsg = _authService.lastAuthError;
    } catch (e) {
      errMsg = _authService.lastAuthError ?? e.toString();
    }

    try {
      if (!mounted) return;
      if (user != null) {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();

        final isBanned = userDoc.data()?['isBanned'] == true;

        if (isBanned) {
          await _authService.signOut();
          if (!mounted) return;

          showDialog(
            context: context,
            builder: (_) => AlertDialog(
              backgroundColor: const Color(0xFF1B202E),
              title: const Text(
                'Akun Diblokir',
                style: TextStyle(color: Color(0xFFF4F5F7)),
              ),
              content: const Text(
                'Akun Anda telah diblokir oleh admin.',
                style: TextStyle(color: Color(0xFFA6ADBB)),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
          return;
        }

        if (!mounted) return;
        Navigator.pushNamedAndRemoveUntil(
          context,
          '/',
          (route) => false,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Login berhasil')),
        );
      } else {
        final text = (errMsg != null && errMsg.trim().isNotEmpty)
            ? 'Login gagal: $errMsg'
            : 'Login dibatalkan atau gagal';
        setState(() => _statusMessage = text);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(text)),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildLoginPage() {
    return SafeArea(
      child: Column(
        children: [
          const Spacer(flex: 2),
          const Text(
            'Login',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),
          if (_statusMessage != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B202E),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF272E42)),
                ),
                child: Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFF4F5F7),
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: ElevatedButton(
              onPressed: _isLoading ? null : _handleGoogleSignIn,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD93829),
                disabledBackgroundColor:
                    const Color(0xFFD93829).withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                minimumSize: const Size.fromHeight(50),
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Masuk dengan Google',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
          const Spacer(flex: 3),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Dengan masuk, Anda menyetujui Kebijakan Privasi',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFA6ADBB), fontSize: 13),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFF4F5F7),
              side: const BorderSide(color: Color(0xFF272E42)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Kebijakan Privasi'),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
