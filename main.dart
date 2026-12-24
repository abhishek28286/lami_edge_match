import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io' show File;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:share_plus/share_plus.dart';
import 'package:screenshot/screenshot.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String baseUrl = 'https://lami-edge-match.onrender.com';
const String appVersionLabel = '1.0.13+13';
const String privacyPolicyUrl = 'https://abhishek28286.github.io/woodmat-privacy/';
const String r2BucketBase =
    'https://pub-e0ec64cdb6d3479988696168424e40b5.r2.dev';

class AdConfig {
  // LIVE AdMob Unit IDs for WoodMat (com.flazzor.woodmat)
  static const String bannerAdUnitId = 'ca-app-pub-4007337675344009/3550489779';
  static const String interstitialAdUnitId =
      'ca-app-pub-4007337675344009/7954795338';
}

const Map<String, List<String>> indiaStatesAndCities = {
  'Rajasthan': [
    'Udaipur',
    'Jaipur',
    'Jodhpur',
    'Kota',
    'Ajmer',
    'Bikaner',
    'Bhilwara',
    'Alwar',
    'Chittorgarh',
    'Other',
  ],
  'Gujarat': [
    'Ahmedabad',
    'Surat',
    'Vadodara',
    'Rajkot',
    'Gandhinagar',
    'Other',
  ],
  'Maharashtra': [
    'Mumbai',
    'Pune',
    'Nagpur',
    'Nashik',
    'Thane',
    'Other',
  ],
  'Delhi': ['New Delhi', 'North Delhi', 'South Delhi', 'Other'],
  'Madhya Pradesh': ['Indore', 'Bhopal', 'Gwalior', 'Jabalpur', 'Other'],
  'Uttar Pradesh': ['Noida', 'Ghaziabad', 'Lucknow', 'Agra', 'Kanpur', 'Other'],
  'Karnataka': ['Bengaluru', 'Mysuru', 'Hubballi', 'Other'],
  'Tamil Nadu': ['Chennai', 'Coimbatore', 'Madurai', 'Other'],
  'Telangana': ['Hyderabad', 'Warangal', 'Other'],
  'West Bengal': ['Kolkata', 'Howrah', 'Siliguri', 'Other'],
  'Punjab': ['Ludhiana', 'Chandigarh', 'Amritsar', 'Other'],
  'Haryana': ['Gurugram', 'Faridabad', 'Panipat', 'Other'],
};

String buildEncodedAssetUrl({
  required String folder, // 'laminate' ya 'edge'
  required String brand,
  required String category,
  required String filename,
}) {
  final String cleanFolder = folder.trim().toLowerCase();
  final String cleanBrand = brand.trim();
  final String rawCat = category.trim().toLowerCase();
  final String cleanCategory = rawCat.contains('text') ? 'texture' : 'solid';

  String cleanFile =
      (filename.contains('/') ? filename.split('/').last : filename).trim();
  if (cleanFile.isNotEmpty &&
      !cleanFile.toLowerCase().endsWith('.jpg') &&
      !cleanFile.toLowerCase().endsWith('.jpeg') &&
      !cleanFile.toLowerCase().endsWith('.png') &&
      !cleanFile.toLowerCase().endsWith('.webp')) {
    cleanFile = '$cleanFile.jpg';
  }

  final String rawPath = filename.trim().isNotEmpty && filename.contains('/')
      ? filename.trim().replaceAll('[', '_').replaceAll(']', '_')
      : '$cleanBrand/$cleanCategory/$cleanFile'
          .replaceAll('[', '_')
          .replaceAll(']', '_');

  final String fullUrl = '$r2BucketBase/$cleanFolder/$rawPath';
  return Uri.encodeFull(fullUrl);
}

class UserProfile {
  static String phone = '';
  static String role = 'Contractor';
  static String city = 'Udaipur';
  static String state = 'Rajasthan';
  static bool isRegistered = false;

  static Future<void> saveSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('phone', phone);
    await prefs.setString('role', role);
    await prefs.setString('city', city);
    await prefs.setString('state', state);
    await prefs.setBool('isRegistered', true);
  }

  static Future<bool> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    bool registered = prefs.getBool('isRegistered') ?? false;
    if (registered) {
      phone = prefs.getString('phone') ?? '';
      role = prefs.getString('role') ?? 'Contractor';
      city = prefs.getString('city') ?? 'Udaipur';
      state = prefs.getString('state') ?? 'Rajasthan';
      isRegistered = true;
    }
    return registered;
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    phone = '';
    role = 'Contractor';
    city = 'Udaipur';
    state = 'Rajasthan';
    isRegistered = false;
  }

  static Future<void> syncLeadToBackend({required String eventType}) async {
    if (kIsWeb || phone.isEmpty) return;
    final payload = jsonEncode({
      'event': eventType,
      'phone': '+91$phone',
      'role': role,
      'city': city,
      'state': state,
      'app_version': appVersionLabel,
      'platform': 'android',
      'timestamp': DateTime.now().toIso8601String(),
    });

    for (final path in ['/api/leads', '/register_user']) {
      try {
        final res = await http
            .post(
              Uri.parse('$baseUrl$path'),
              headers: {'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return;
        }
      } catch (_) {}
    }
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  bool loggedIn = await UserProfile.loadSession();

  if (!kIsWeb) {
    try {
      await MobileAds.instance.initialize();
    } catch (e) {
      debugPrint("AdMob initialization error: $e");
    }
    if (loggedIn) {
      UserProfile.syncLeadToBackend(eventType: 'app_open');
    }
  }

  runApp(FlazzorMasterApp(isLoggedIn: loggedIn));
}

class FlazzorMasterApp extends StatelessWidget {
  final bool isLoggedIn;
  const FlazzorMasterApp({Key? key, required this.isLoggedIn}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'WoodMat',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: isLoggedIn ? const MasterHomeScreen() : const AuthScreen(),
    );
  }
}

class GoogleAdMobBannerWidget extends StatefulWidget {
  const GoogleAdMobBannerWidget({Key? key}) : super(key: key);

  @override
  State<GoogleAdMobBannerWidget> createState() => _GoogleAdMobBannerWidgetState();
}

class _GoogleAdMobBannerWidgetState extends State<GoogleAdMobBannerWidget> {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _loadBannerAd();
    }
  }

  void _loadBannerAd() {
    _bannerAd = BannerAd(
      adUnitId: AdConfig.bannerAdUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (mounted) setState(() => _isAdLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isAdLoaded = false;
            });
          }
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || !_isAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }
    return Container(
      alignment: Alignment.center,
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: AdWidget(ad: _bannerAd!),
    );
  }
}

class InterstitialAdManager {
  static InterstitialAd? _interstitialAd;
  static bool _isLoading = false;

  static void load() {
    if (kIsWeb || _isLoading || _interstitialAd != null) return;
    _isLoading = true;
    InterstitialAd.load(
      adUnitId: AdConfig.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _isLoading = false;
        },
        onAdFailedToLoad: (error) {
          _interstitialAd = null;
          _isLoading = false;
        },
      ),
    );
  }

  static void showThenRun({
    required bool isSubscribed,
    required VoidCallback onComplete,
  }) {
    if (kIsWeb || isSubscribed) {
      onComplete();
      return;
    }

    final ad = _interstitialAd;
    _interstitialAd = null;
    load();

    if (ad == null) {
      onComplete();
      return;
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        onComplete();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        onComplete();
      },
    );
    ad.show();
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({Key? key}) : super(key: key);

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();

  String _selectedRole = 'Contractor';
  String _selectedState = 'Rajasthan';
  String _selectedCity = 'Udaipur';
  String _generatedOtp = '';
  bool _acceptedTerms = false;
  bool _otpSent = false;
  bool _isLoading = false;

  final RegExp _indianMobileRegex = RegExp(r'^[6-9]\d{9}$');

  void _sendOtp() {
    final String phone = _phoneController.text.trim();
    if (!_indianMobileRegex.hasMatch(phone)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                "????? 10 ????? ?? ??? ?????? ?????? ???? (6-9 ?? ????) ??????")),
      );
      return;
    }
    if (_selectedState.isEmpty || _selectedCity.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("????? ???? ?? ??? State ?? City ??????")),
      );
      return;
    }
    if (!_acceptedTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("????? Privacy Policy ?? Terms ???????? ?? ??? ?????")),
      );
      return;
    }

    setState(() => _isLoading = true);
    _generatedOtp =
        (1000 + (DateTime.now().millisecondsSinceEpoch % 9000)).toString();

    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _otpSent = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                "OTP ????? ??: $_generatedOtp (SMS gateway ?????? ?? verification code)")),
      );
    });
  }

  void _verifyOtp() async {
    final String otp = _otpController.text.trim();
    if (otp.isEmpty || otp != _generatedOtp) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("??? OTP! ???? ??? ??? 4-digit OTP ??????")),
      );
      return;
    }

    UserProfile.phone = _phoneController.text.trim();
    UserProfile.role = _selectedRole;
    UserProfile.city = _selectedCity;
    UserProfile.state = _selectedState;
    UserProfile.isRegistered = true;

    await UserProfile.saveSession();
    await UserProfile.syncLeadToBackend(eventType: 'registration');

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const MasterHomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cities = indiaStatesAndCities[_selectedState] ?? ['Other'];
    if (!cities.contains(_selectedCity)) {
      _selectedCity = cities.first;
    }

    return Scaffold(
      backgroundColor: const Color(0xFF14233C),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const GoogleAdMobBannerWidget(),
                  const Text("WoodMat",
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF14233C))),
                  const SizedBox(height: 4),
                  const Text("Pan-India B2B Furniture Suite (Flazzor)",
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    enabled: !_otpSent,
                    decoration: const InputDecoration(
                        labelText: "Mobile Number",
                        prefixText: "+91 ",
                        border: OutlineInputBorder(),
                        counterText: ""),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedRole,
                    decoration: const InputDecoration(
                        labelText: "Profession / Role",
                        border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(
                          value: 'Contractor',
                          child: Text('??????? / ???????? (Contractor)')),
                      DropdownMenuItem(
                          value: 'Architect',
                          child: Text('?????????? / ??????? (Architect)')),
                      DropdownMenuItem(
                          value: 'FactoryOwner',
                          child: Text('???????? ??? (Factory Owner)')),
                    ],
                    onChanged: _otpSent
                        ? null
                        : (val) =>
                            setState(() => _selectedRole = val ?? 'Contractor'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedState,
                    decoration: const InputDecoration(
                        labelText: "State (?????)",
                        border: OutlineInputBorder()),
                    items: indiaStatesAndCities.keys
                        .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                        .toList(),
                    onChanged: _otpSent
                        ? null
                        : (val) {
                            if (val == null) return;
                            final nextCities =
                                indiaStatesAndCities[val] ?? ['Other'];
                            setState(() {
                              _selectedState = val;
                              _selectedCity = nextCities.first;
                            });
                          },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedCity,
                    decoration: const InputDecoration(
                        labelText: "City (???)", border: OutlineInputBorder()),
                    items: cities
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: _otpSent
                        ? null
                        : (val) => setState(
                            () => _selectedCity = val ?? cities.first),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    value: _acceptedTerms,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (val) =>
                        setState(() => _acceptedTerms = val ?? false),
                    title: const Text(
                      "??? Privacy Policy, Terms ?? lead/usage logging ?? ???? ????",
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_otpSent) ...[
                    TextField(
                        controller: _otpController,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        decoration: const InputDecoration(
                            labelText: "Enter 4-digit OTP",
                            border: OutlineInputBorder(),
                            counterText: "")),
                    const SizedBox(height: 12),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF14233C),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed:
                          _isLoading ? null : (_otpSent ? _verifyOtp : _sendOtp),
                      child: _isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : Text(
                              _otpSent
                                  ? "Verify OTP & Enter"
                                  : "Get OTP & Register",
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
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
}

class MasterHomeScreen extends StatefulWidget {
  const MasterHomeScreen({Key? key}) : super(key: key);

  @override
  State<MasterHomeScreen> createState() => _MasterHomeScreenState();
}

class _MasterHomeScreenState extends State<MasterHomeScreen> {
  int laminateCredits = 5;
  int edgeCredits = 5;
  int cutListCredits = 5;
  bool isSubscribed = false;

  @override
  void initState() {
    super.initState();
    InterstitialAdManager.load();
  }

  void _showSubscriptionDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.workspace_premium, color: Colors.amber, size: 28),
          SizedBox(width: 8),
          Text("Flazzor Pro Pass")
        ]),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Ads dekhne ki jhanjhat hamesha ke liye khatm karein!",
                style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 10),
            Text("? Unlimited Laminate & Edge Matching"),
            Text("? Unlimited CutList Optimizer"),
            Text("? No Google Ads / No Credit Limits"),
            SizedBox(height: 15),
            Text("Sirf ?199 / Month",
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.green)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white),
            onPressed: () {
              if (mounted) setState(() => isSubscribed = true);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      "?? Congratulations! You are now a Flazzor Pro Member.")));
            },
            child: const Text("Subscribe Now (?199)"),
          ),
        ],
      ),
    );
  }

  void _showCreditPopup(String toolName, Function onCreditsAdded) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Out of $toolName Credits!"),
        content: const Text(
            "Aapke free credits khatam ho gaye hain. 30 sec ka reward video dekh kar free credits lein!"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
                foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(context);
              onCreditsAdded();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text("?? Reward video watched! +5 Credits added.")));
            },
            child: const Text("Watch 30s Video (+5 Credits)"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("WoodMat",
                    style: TextStyle(color: Colors.white, fontSize: 15)),
                Text("${UserProfile.role} | ${UserProfile.city}",
                    style:
                        const TextStyle(color: Colors.blueAccent, fontSize: 11)),
              ],
            ),
            Row(
              children: [
                GestureDetector(
                  onTap: _showSubscriptionDialog,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color:
                            isSubscribed ? Colors.green : Colors.amber.shade700,
                        borderRadius: BorderRadius.circular(15)),
                    child: Text(isSubscribed ? "PRO ?" : "Pro ?199",
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.logout, color: Colors.white, size: 18),
                  onPressed: () async {
                    await UserProfile.clearSession();
                    if (!mounted) return;
                    Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                            builder: (context) => const AuthScreen()));
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      body: Container(
        color: Colors.grey.shade50,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const GoogleAdMobBannerWidget(),
                const Text("WOODMAT MASTER SUITE",
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF14233C),
                        letterSpacing: 1.1)),
                const SizedBox(height: 6),
                const Text("Flazzor Interiors B2B Solution",
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.blueAccent)),
                const SizedBox(height: 30),
                Wrap(
                  spacing: 15,
                  runSpacing: 15,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () {
                        if (isSubscribed || laminateCredits > 0) {
                          if (!isSubscribed && mounted) {
                            setState(() => laminateCredits--);
                          }
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (context) => LaminateMatchingScreen(
                                      isSubscribed: isSubscribed)));
                        } else {
                          _showCreditPopup("Laminate Matching", () {
                            if (mounted) setState(() => laminateCredits += 5);
                          });
                        }
                      },
                      icon: const Icon(Icons.layers, size: 22),
                      label: Text(
                          "Laminate Matching\n(Credits: ${isSubscribed ? '8' : laminateCredits})"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade800,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12)),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        if (isSubscribed || edgeCredits > 0) {
                          if (!isSubscribed && mounted) {
                            setState(() => edgeCredits--);
                          }
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (context) => EdgeBandingScreen(
                                      isSubscribed: isSubscribed)));
                        } else {
                          _showCreditPopup("Edge Banding", () {
                            if (mounted) setState(() => edgeCredits += 5);
                          });
                        }
                      },
                      icon: const Icon(Icons.border_style, size: 22),
                      label: Text(
                          "Edge Banding\n(Credits: ${isSubscribed ? '8' : edgeCredits})"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12)),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        if (isSubscribed || cutListCredits > 0) {
                          if (!isSubscribed && mounted) {
                            setState(() => cutListCredits--);
                          }
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (context) => CutListDirectScreen(
                                      url: '$baseUrl/cutlist_optimizer')));
                        } else {
                          _showCreditPopup("CutList Optimizer", () {
                            if (mounted) setState(() => cutListCredits += 5);
                          });
                        }
                      },
                      icon: const Icon(Icons.dashboard_customize, size: 22),
                      label: Text(
                          "CutList Optimizer\n(Credits: ${isSubscribed ? '8' : cutListCredits})"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange.shade800,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 35),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) =>
                                  const TrainingManualScreen())),
                      icon: const Icon(Icons.menu_book, size: 18),
                      label: const Text("?? ???????? ?????? (?????)"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal.shade700,
                          foregroundColor: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) =>
                                  const CatalogRequestScreen())),
                      icon: const Icon(Icons.folder_shared, size: 18),
                      label: const Text("?? Add Catalog (?200)"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.purple.shade700,
                          foregroundColor: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                const GoogleAdMobBannerWidget(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CutListDirectScreen extends StatefulWidget {
  final String url;
  const CutListDirectScreen({Key? key, required this.url}) : super(key: key);

  @override
  State<CutListDirectScreen> createState() => _CutListDirectScreenState();
}

class _CutListDirectScreenState extends State<CutListDirectScreen> {
  WebViewController? _controller;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _isLoading = false;
      return;
    }
    try {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF14233C))
        ..setNavigationDelegate(NavigationDelegate(
          onPageFinished: (String url) {
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (error) {
            if (mounted) setState(() => _isLoading = false);
          },
        ))
        ..loadRequest(Uri.parse(widget.url));
    } catch (e) {
      _isLoading = false;
    }
  }

  void _triggerShareReport() {
    Share.share(
      "?? Flazzor WoodMat - CutList Optimizer Report\n\n"
      "Aapke liye cutting layout aur optimization report taiyar hai:\n${widget.url}",
      subject: "WoodMat CutList Optimizer Report",
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: const Text("WoodMat CutList Optimizer Pro",
            style: TextStyle(color: Colors.white, fontSize: 16)),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.share, color: Colors.white),
            onPressed: _triggerShareReport,
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_controller != null)
            WebViewWidget(controller: _controller!)
          else
            const Center(child: Text("CutList Optimizer WebView unavailable")),
          if (_isLoading)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}

class TrainingManualScreen extends StatelessWidget {
  const TrainingManualScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: const Text("???????? ?????? (?????)",
            style: TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          Text("WoodMat ????? ???? ?? ????",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          SizedBox(height: 12),
          Text("1. Laminate Matching: Gallery ?? Camera ?? ????? ?????, ?????? ? ?????? (Solid/Texture) ?????, ?? 'MATCH START' ??????"),
          SizedBox(height: 8),
          Text("2. Edge Banding: ???? ?? laminate ?? ????? ??? edge banding ????? ?? ??????? ???? ?????"),
          SizedBox(height: 8),
          Text("3. CutList Optimizer: ????????/HDHMR ????? ????? ????? ?? ??? ??? ? ????? ????? ??????"),
        ],
      ),
    );
  }
}

class CatalogRequestScreen extends StatelessWidget {
  const CatalogRequestScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: const Text("Add Catalog (?200)",
            style: TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("??? ?????? ????????",
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            const Text(
                "???? PDF/???? ?????? ???????? ?? ??? WhatsApp ?? ??? ?? ?????? ?????"),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () {
                Share.share(
                    "Namaste Flazzor WoodMat, mujhe naya catalog add karwana hai. Mobile: +91${UserProfile.phone}");
              },
              icon: const Icon(Icons.share),
              label: const Text("Send Catalog Request"),
            ),
          ],
        ),
      ),
    );
  }
}

class LaminateMatchingScreen extends StatefulWidget {
  final bool isSubscribed;
  const LaminateMatchingScreen({Key? key, required this.isSubscribed})
      : super(key: key);

  @override
  State<LaminateMatchingScreen> createState() => _LaminateMatchingScreenState();
}

class _LaminateMatchingScreenState extends State<LaminateMatchingScreen> {
  final ImagePicker _picker = ImagePicker();
  final ScreenshotController _screenshotController = ScreenshotController();

  File? _imageFile;
  Uint8List? _imageBytes;
  List<String> _allBrands = [];
  Set<String> _selectedBrands = {};
  String _selectedType = 'solid';
  List _matches = [];
  bool _isLoading = false;
  bool _isMatching = false;

  @override
  void initState() {
    super.initState();
    _fetchBrands();
  }

  Future<void> _fetchBrands() async {
    setState(() => _isLoading = true);
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/get_brands'))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = List<String>.from(data['laminate_brands'] ?? []);
        if (mounted) {
          setState(() {
            _allBrands = list;
            _selectedBrands = list.toSet();
          });
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _pickImage(ImageSource source) async {
    final picked = await _picker.pickImage(source: source, imageQuality: 85);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _imageBytes = bytes;
      if (!kIsWeb) _imageFile = File(picked.path);
      _matches = [];
    });
  }

  Future<void> _runMatch() async {
    if (_imageBytes == null) return;
    setState(() => _isMatching = true);
    try {
      final request =
          http.MultipartRequest('POST', Uri.parse('$baseUrl/match_laminate'));
      request.fields['brands'] = _selectedBrands.join(',');
      request.fields['type'] = _selectedType;
      request.fields['crop_x'] = '0.5';
      request.fields['crop_y'] = '0.5';
      request.files.add(http.MultipartFile.fromBytes(
        'image',
        _imageBytes!,
        filename: 'query.jpg',
      ));

      final streamed =
          await request.send().timeout(const Duration(seconds: 30));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode == 200) {
        final data = jsonDecode(body);
        final raw = List<dynamic>.from(data['matches'] ?? []);
        if (mounted) {
          setState(() {
            _matches = raw.map((e) => Map<String, dynamic>.from(e)).toList();
          });
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isMatching = false);
  }

  Future<void> _exportReport() async {
    final image = await _screenshotController.capture();
    if (image == null || kIsWeb) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/woodmat_laminate_report.png');
    await file.writeAsBytes(image);
    await Share.shareXFiles([XFile(file.path)],
        text: 'WoodMat Laminate Matching Report');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: const Text("WoodMat Laminate Matching",
            style: TextStyle(color: Colors.white, fontSize: 16)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          Expanded(
            child: Screenshot(
              controller: _screenshotController,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          "Select Brands (${_selectedBrands.length} / ${_allBrands.length})",
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (_selectedBrands.length == _allBrands.length) {
                              _selectedBrands.clear();
                            } else {
                              _selectedBrands = _allBrands.toSet();
                            }
                          });
                        },
                        child: Text(_selectedBrands.length == _allBrands.length
                            ? "Deselect All"
                            : "Select All"),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text("Type: "),
                      Radio<String>(
                        value: 'solid',
                        groupValue: _selectedType,
                        onChanged: (v) =>
                            setState(() => _selectedType = v ?? 'solid'),
                      ),
                      const Text("Solid"),
                      Radio<String>(
                        value: 'texture',
                        groupValue: _selectedType,
                        onChanged: (v) =>
                            setState(() => _selectedType = v ?? 'texture'),
                      ),
                      const Text("Texture"),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library),
                        label: const Text("Gallery"),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green.shade700,
                            foregroundColor: Colors.white),
                        onPressed: () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text("Camera"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_imageBytes != null)
                    Container(
                      height: 200,
                      color: Colors.black,
                      child: Image.memory(_imageBytes!, fit: BoxFit.contain),
                    ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed:
                        (_imageBytes == null || _isMatching) ? null : _runMatch,
                    child: _isMatching
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text("MATCH START",
                            style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 12),
                  ..._matches.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final m = entry.value;
                    final String brand = (m['brand'] ?? '').toString();
                    final String category =
                        (m['category'] ?? _selectedType).toString();
                    final String filename = (m['filename'] ?? '').toString();
                    final String name = (m['name'] ?? filename).toString();
                    final double score =
                        ((m['score'] ?? 0) as num).toDouble() * 100.0;
                    final String imgUrl = buildEncodedAssetUrl(
                      folder: 'laminate',
                      brand: brand,
                      category: category,
                      filename: filename,
                    );
                    return Card(
                      child: ListTile(
                        leading: Image.network(
                          imgUrl,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.broken_image, size: 40),
                        ),
                        title: Text("Rank $idx - $brand",
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("Code: $name | Type: $category"),
                        trailing: Text("${score.toStringAsFixed(1)}%",
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold)),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          if (_matches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white),
                  onPressed: _exportReport,
                  icon: const Icon(Icons.download),
                  label: const Text("Export Report as JPG Image"),
                ),
              ),
            ),
          if (_isLoading) const LinearProgressIndicator(),
          const GoogleAdMobBannerWidget(),
        ],
      ),
    );
  }
}

class EdgeBandingScreen extends StatefulWidget {
  final bool isSubscribed;
  const EdgeBandingScreen({Key? key, required this.isSubscribed})
      : super(key: key);

  @override
  State<EdgeBandingScreen> createState() => _EdgeBandingScreenState();
}

class _EdgeBandingScreenState extends State<EdgeBandingScreen> {
  final ImagePicker _picker = ImagePicker();
  final ScreenshotController _screenshotController = ScreenshotController();

  Uint8List? _imageBytes;
  List<String> _allBrands = [];
  Set<String> _selectedBrands = {};
  String _selectedType = 'solid';
List _matches = [];
  bool _isLoading = false;
  bool _isMatching = false;

  @override
  void initState() {
    super.initState();
    _fetchBrands();
  }

  Future<void> _fetchBrands() async {
    setState(() => _isLoading = true);
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/get_brands'))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final list = List<String>.from(data['edge_brands'] ?? []);
        if (mounted) {
          setState(() {
            _allBrands = list;
            _selectedBrands = list.toSet();
          });
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _pickImage(ImageSource source) async {
    final picked = await _picker.pickImage(source: source, imageQuality: 85);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _imageBytes = bytes;
      _matches = [];
    });
  }

  Future<void> _runMatch() async {
    if (_imageBytes == null) return;
    setState(() => _isMatching = true);
    try {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/match'));
      request.fields['brands'] = _selectedBrands.join(',');
      request.fields['type'] = _selectedType;
      request.fields['crop_x'] = '0.5';
      request.fields['crop_y'] = '0.5';
      request.files.add(http.MultipartFile.fromBytes(
        'image',
        _imageBytes!,
        filename: 'query.jpg',
      ));

      final streamed =
          await request.send().timeout(const Duration(seconds: 30));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode == 200) {
        final data = jsonDecode(body);
        final raw = List<dynamic>.from(data['matches'] ?? []);
        if (mounted) {
          setState(() {
            _matches = raw.map((e) => Map<String, dynamic>.from(e)).toList();
          });
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _isMatching = false);
  }

  Future<void> _exportReport() async {
    final image = await _screenshotController.capture();
    if (image == null || kIsWeb) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/woodmat_edge_report.png');
    await file.writeAsBytes(image);
    await Share.shareXFiles([XFile(file.path)],
        text: 'WoodMat Edge Banding Report');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF14233C),
        title: const Text("WoodMat Edge Banding",
            style: TextStyle(color: Colors.white, fontSize: 16)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          Expanded(
            child: Screenshot(
              controller: _screenshotController,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          "Select Brands (${_selectedBrands.length} / ${_allBrands.length})",
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (_selectedBrands.length == _allBrands.length) {
                              _selectedBrands.clear();
                            } else {
                              _selectedBrands = _allBrands.toSet();
                            }
                          });
                        },
                        child: Text(_selectedBrands.length == _allBrands.length
                            ? "Deselect All"
                            : "Select All"),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text("Type: "),
                      Radio<String>(
                        value: 'solid',
                        groupValue: _selectedType,
                        onChanged: (v) =>
                            setState(() => _selectedType = v ?? 'solid'),
                      ),
                      const Text("Solid"),
                      Radio<String>(
                        value: 'texture',
                        groupValue: _selectedType,
                        onChanged: (v) =>
                            setState(() => _selectedType = v ?? 'texture'),
                      ),
                      const Text("Texture"),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library),
                        label: const Text("Gallery"),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green.shade700,
                            foregroundColor: Colors.white),
                        onPressed: () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text("Camera"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_imageBytes != null)
                    Container(
                      height: 200,
                      color: Colors.black,
                      child: Image.memory(_imageBytes!, fit: BoxFit.contain),
                    ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed:
                        (_imageBytes == null || _isMatching) ? null : _runMatch,
                    child: _isMatching
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text("MATCH START",
                            style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 12),
                  ..._matches.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final m = entry.value;
                    final String brand = (m['brand'] ?? '').toString();
                    final String category =
                        (m['category'] ?? _selectedType).toString();
                    final String filename = (m['filename'] ?? '').toString();
                    final String name = (m['name'] ?? filename).toString();
                    final double score =
                        ((m['score'] ?? 0) as num).toDouble() * 100.0;
                    final String imgUrl = buildEncodedAssetUrl(
                      folder: 'edge',
                      brand: brand,
                      category: category,
                      filename: filename,
                    );
                    return Card(
                      child: ListTile(
                        leading: Image.network(
                          imgUrl,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.broken_image, size: 40),
                        ),
                        title: Text("Rank $idx - $brand",
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("Code: $name | Type: $category"),
                        trailing: Text("${score.toStringAsFixed(1)}%",
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold)),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          if (_matches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white),
                  onPressed: _exportReport,
                  icon: const Icon(Icons.download),
                  label: const Text("Export Report as JPG Image"),
                ),
              ),
            ),
          if (_isLoading) const LinearProgressIndicator(),
          const GoogleAdMobBannerWidget(),
        ],
      ),
    );
  }
}

