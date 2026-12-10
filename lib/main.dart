import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// URL katalog skill online. Ubah bila nama repo berubah.
/// Aplikasi selalu mengambil daftar terbaru dari sini, jadi skill baru
/// cukup ditambahkan ke skills.json di repo — tanpa update APK.
const String kManifestUrl =
    'https://raw.githubusercontent.com/tutorialunfaed3/muse-skill-hub/main/skills.json';

/// Versi aplikasi ini. Naikkan setiap rilis baru agar pemberitahuan
/// pembaruan bekerja.
const String kAppVersion = '1.6.0';

/// Rilis terbaru di GitHub (sumber pemberitahuan pembaruan).
const String kLatestReleaseApi =
    'https://api.github.com/repos/tutorialunfaed3/muse-skill-hub/releases/latest';

/// Link unduh permanen (tanpa kedaluwarsa): selalu menunjuk APK terbaru.
const String kPermanentDownloadUrl =
    'https://github.com/tutorialunfaed3/muse-skill-hub/releases/latest/download/muse-skill-hub.apk';

int _compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.replaceAll('v', '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// Memeriksa rilis terbaru. Bila ada versi lebih baru dari aplikasi ini,
/// tampilkan dialog "Pembaruan Tersedia" dengan pilihan Perbarui / Lewati.
/// Versi yang dilewati tidak ditampilkan lagi sampai ada versi yang lebih
/// baru lagi. [manual] = true bila pengguna menekan tombol cek sendiri.
Future<void> checkForAppUpdate(BuildContext context,
    {bool manual = false}) async {
  try {
    final res = await http.get(Uri.parse(kLatestReleaseApi), headers: {
      'Accept': 'application/vnd.github+json',
    }).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Tidak bisa memeriksa pembaruan saat ini.')));
      }
      return;
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = data['tag_name']?.toString() ?? '';
    final notes = data['body']?.toString() ?? '';
    String downloadUrl = kPermanentDownloadUrl;
    final assets = data['assets'] as List? ?? [];
    for (final a in assets) {
      final m = a as Map<String, dynamic>;
      if ((m['name']?.toString() ?? '').endsWith('.apk')) {
        downloadUrl = m['browser_download_url']?.toString() ?? downloadUrl;
        break;
      }
    }
    if (_compareVersions(tag, kAppVersion) <= 0) {
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Aplikasi sudah versi terbaru.')));
      }
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!manual && prefs.getString('skipped_update') == tag) return;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pembaruan Tersedia'),
        content: SingleChildScrollView(
          child: Text(
            'Muse Skill Hub $tag sudah tersedia '
            '(versi Anda: v$kAppVersion).\n\n$notes',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await prefs.setString('skipped_update', tag);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Lewati Dulu'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              launchUrl(Uri.parse(downloadUrl),
                  mode: LaunchMode.externalApplication);
            },
            child: const Text('Perbarui Sekarang'),
          ),
        ],
      ),
    );
  } catch (_) {
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Tidak bisa memeriksa pembaruan saat ini.')));
    }
  }
}

void main() => runApp(const SkillHubApp());

class Skill {
  final String id;
  final String name;
  final String category;
  final String version;
  final String author;
  final String shortDesc;
  final String longDesc;
  final String github;
  final String install;
  final bool featured;

  Skill.fromJson(Map<String, dynamic> j)
      : id = j['id']?.toString() ?? '',
        name = j['name']?.toString() ?? 'Tanpa nama',
        category = j['category']?.toString() ?? 'Umum',
        version = j['version']?.toString() ?? '1.0.0',
        author = j['author']?.toString() ?? '-',
        shortDesc = j['short']?.toString() ?? '',
        longDesc = j['long']?.toString() ?? '',
        github = j['github']?.toString() ?? '',
        install = j['install']?.toString() ?? '',
        featured = j['featured'] == true;
}

class SkillHubApp extends StatelessWidget {
  const SkillHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Muse Skill Hub',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: Brightness.dark,
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  List<Skill> _skills = [];
  Set<String> _installed = {};
  bool _loading = true;
  String _source = '';
  String _query = '';
  String _category = 'Semua';

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkForAppUpdate(context);
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final prefs = await SharedPreferences.getInstance();
    _installed = (prefs.getStringList('installed') ?? []).toSet();

    List<Skill> parsed = [];
    var source = 'katalog bawaan aplikasi';
    try {
      final res = await http
          .get(Uri.parse(kManifestUrl))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        parsed = _parse(res.body);
        source = 'katalog online (GitHub)';
      }
    } catch (_) {
      // Offline / repo belum ada: pakai katalog bawaan.
    }
    if (parsed.isEmpty) {
      final raw = await rootBundle.loadString('assets/skills.json');
      parsed = _parse(raw);
    }
    if (!mounted) return;
    setState(() {
      _skills = parsed;
      _source = source;
      _loading = false;
    });
  }

  List<Skill> _parse(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final list = (data['skills'] as List? ?? []);
    return list
        .map((e) => Skill.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> _setInstalled(String id, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (value) {
        _installed.add(id);
      } else {
        _installed.remove(id);
      }
    });
    await prefs.setStringList('installed', _installed.toList());
  }

  List<String> get _categories =>
      ['Semua', ...{for (final s in _skills) s.category}];

  List<Skill> get _visible => _skills.where((s) {
        final q = _query.toLowerCase();
        final matchQ = q.isEmpty ||
            s.name.toLowerCase().contains(q) ||
            s.shortDesc.toLowerCase().contains(q);
        final matchC = _category == 'Semua' || s.category == _category;
        return matchQ && matchC;
      }).toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Muse Skill Hub'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat ulang katalog',
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(
              index: _tab,
              children: [
                _catalogTab(),
                _installedTab(),
                const DeveloperGate(),
                const CommunityTab(),
                const ConnectTab(),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.extension), label: 'Skill'),
          NavigationDestination(
              icon: Icon(Icons.check_circle), label: 'Terpasang'),
          NavigationDestination(icon: Icon(Icons.add_box), label: 'Tambah'),
          NavigationDestination(icon: Icon(Icons.groups), label: 'Komunitas'),
          NavigationDestination(icon: Icon(Icons.link), label: 'Sambungkan'),
        ],
      ),
    );
  }

  Widget _catalogTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Cari skill…',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final c in _categories)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: _category == c,
                    onSelected: (_) => setState(() => _category = c),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${_visible.length} skill • sumber: $_source',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _visible.length,
            itemBuilder: (context, i) => _skillCard(_visible[i]),
          ),
        ),
      ],
    );
  }

  Widget _skillCard(Skill s) {
    final installed = _installed.contains(s.id);
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(s.featured ? Icons.star : Icons.extension),
        ),
        title: Text(s.name),
        subtitle: Text(
          '${s.shortDesc}\n${s.category} • v${s.version} • oleh ${s.author}',
        ),
        isThreeLine: true,
        trailing: installed
            ? const Icon(Icons.check_circle, color: Colors.green)
            : const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SkillDetailPage(
              skill: s,
              installed: installed,
              onToggleInstalled: (v) => _setInstalled(s.id, v),
            ),
          ),
        ),
      ),
    );
  }

  Widget _installedTab() {
    final mine = _skills.where((s) => _installed.contains(s.id)).toList();
    if (mine.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Belum ada skill yang ditandai terpasang.\n'
            'Buka tab Skill, pilih skill, lalu ketuk "Pasang Skill".',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: mine.length,
      itemBuilder: (context, i) => _skillCard(mine[i]),
    );
  }
}

class SkillDetailPage extends StatelessWidget {
  final Skill skill;
  final bool installed;
  final ValueChanged<bool> onToggleInstalled;

  const SkillDetailPage({
    super.key,
    required this.skill,
    required this.installed,
    required this.onToggleInstalled,
  });

  Future<void> _install(BuildContext context) async {
    final cmd = skill.install.isNotEmpty
        ? skill.install
        : 'Muse, pasang skill ${skill.name} dari ${skill.github}';
    await Clipboard.setData(ClipboardData(text: cmd));
    onToggleInstalled(true);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Perintah pasang tersalin. Tempel di chat Muse (WhatsApp) untuk memasang.'),
        duration: Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(skill.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              Chip(label: Text(skill.category)),
              Chip(label: Text('v${skill.version}')),
              Chip(label: Text('oleh ${skill.author}')),
              if (installed)
                const Chip(
                  avatar: Icon(Icons.check, size: 16),
                  label: Text('Terpasang'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(skill.longDesc,
              style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Pasang Skill'),
            onPressed: () => _install(context),
          ),
          const SizedBox(height: 8),
          const Text(
            'Tombol ini menyalin perintah pasang. Tempel perintah itu di '
            'chat Muse, dan Muse memasang skill-nya untuk tuan murad.',
          ),
          if (skill.github.isNotEmpty) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.code),
              label: const Text('Buka di GitHub'),
              onPressed: () => launchUrl(Uri.parse(skill.github),
                  mode: LaunchMode.externalApplication),
            ),
          ],
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Tandai sudah terpasang di Muse'),
            value: installed,
            onChanged: onToggleInstalled,
          ),
        ],
      ),
    );
  }
}

class AddSkillTab extends StatefulWidget {
  const AddSkillTab({super.key});

  @override
  State<AddSkillTab> createState() => _AddSkillTabState();
}

class _AddSkillTabState extends State<AddSkillTab> {
  final _name = TextEditingController();
  final _category = TextEditingController(text: 'Video');
  final _short = TextEditingController();
  final _long = TextEditingController();
  final _github = TextEditingController();
  final _version = TextEditingController(text: '1.0.0');
  String _output = '';

  void _generate() {
    final id = _name.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final entry = {
      'id': id,
      'name': _name.text.trim(),
      'category': _category.text.trim(),
      'version': _version.text.trim(),
      'author': 'abdmurad',
      'short': _short.text.trim(),
      'long': _long.text.trim(),
      'github': _github.text.trim(),
      'install':
          'Muse, pasang skill ${_name.text.trim()} dari ${_github.text.trim()}',
      'featured': false,
    };
    setState(() {
      _output = const JsonEncoder.withIndent('  ').convert(entry);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Skill baru tuan murad',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Isi formulir ini untuk skill baru. Aplikasi membuatkan entri '
          'katalognya; kirim entri itu ke Muse di chat, dan Muse '
          'menambahkannya ke skills.json di GitHub — aplikasi langsung '
          'menampilkan skill baru tanpa update APK.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          decoration: const InputDecoration(
              labelText: 'Nama skill', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _category,
          decoration: const InputDecoration(
              labelText: 'Kategori (Video, Afiliasi, 3D & Web, …)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _short,
          decoration: const InputDecoration(
              labelText: 'Deskripsi singkat (1 kalimat)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _long,
          maxLines: 3,
          decoration: const InputDecoration(
              labelText: 'Deskripsi lengkap', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _github,
          decoration: const InputDecoration(
              labelText: 'Link GitHub skill', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _version,
          decoration: const InputDecoration(
              labelText: 'Versi', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('Buat Entri Katalog'),
          onPressed: _generate,
        ),
        if (_output.isNotEmpty) ...[
          const SizedBox(height: 16),
          SelectableText(_output),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Salin Entri'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _output));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text(
                        'Entri tersalin — kirim ke Muse untuk ditambahkan ke katalog.')),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Tab Komunitas: tombol bergabung ke komunitas WhatsApp tutorial
/// milik tuan murad.
class CommunityTab extends StatelessWidget {
  const CommunityTab({super.key});

  static const String _waLink =
      'https://chat.whatsapp.com/Ityho4TvgBGDopAO3PmBkB';

  /// Reel Facebook tuan murad: tutorial cara mendaftar akun Muse AI.
  static const String _tutorialLink =
      'https://www.facebook.com/share/v/1EGs8Po6Kj/';

  /// Kode token tuan murad: pengguna baru memasukkan kode ini saat
  /// mendaftar untuk mendapatkan 1 milyar token.
  static const String _tokenCode = '66QP3O';

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const CircleAvatar(
          radius: 36,
          child: Icon(Icons.groups, size: 36),
        ),
        const SizedBox(height: 16),
        Text(
          'Komunitas WhatsApp',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Bergabunglah dengan komunitas WhatsApp tuan murad: tempat '
          'berbagi tutorial, skill Muse terbaru, dan saling membantu '
          'sesama kreator. Gratis untuk semua yang mau belajar.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          icon: const Icon(Icons.chat),
          label: const Text('Gabung Komunitas WhatsApp'),
          onPressed: () => launchUrl(Uri.parse(_waLink),
              mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Salin Link Undangan'),
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: _waLink));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Link undangan tersalin.')),
            );
          },
        ),
        const SizedBox(height: 32),
        const Divider(),
        const SizedBox(height: 16),
        Text(
          'Baru pertama kali pakai Muse AI?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Tonton video tutorial tuan murad: cara mendaftar akun '
          'Muse AI tanpa gagal, langkah demi langkah sampai berhasil.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.play_circle),
          label: const Text('Cara Mendaftar Akun Muse AI Tanpa Gagal'),
          onPressed: () => launchUrl(Uri.parse(_tutorialLink),
              mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 32),
        const Divider(),
        const SizedBox(height: 16),
        Text(
          'Dapatkan 1 Milyar Token',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Masukkan kode ini saat mendaftar untuk mendapatkan '
          '1 milyar token. Tekan lama pada kode untuk menyalinnya.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onLongPress: () async {
            await Clipboard.setData(const ClipboardData(text: _tokenCode));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('Kode 66QP3O tersalin ke papan klip.')),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              border: Border.all(
                  color: Theme.of(context).colorScheme.primary, width: 2),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Text(
                  _tokenCode,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 6,
                      ),
                ),
                const SizedBox(height: 4),
                const Text('Tekan lama untuk menyalin'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Salin Kode'),
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: _tokenCode));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('Kode 66QP3O tersalin ke papan klip.')),
            );
          },
        ),
      ],
    );
  }
}

/// Gerbang pengembang: menu Tambah Skill hanya bisa dibuka setelah
/// memasukkan password pengembang. Password tidak disimpan sebagai teks
/// biasa — yang dibandingkan adalah hash SHA-256-nya.
class DeveloperGate extends StatefulWidget {
  const DeveloperGate({super.key});

  @override
  State<DeveloperGate> createState() => _DeveloperGateState();
}

class _DeveloperGateState extends State<DeveloperGate> {
  // SHA-256 dari password pengembang tuan murad.
  static const String _passwordHash =
      'c3c7b2cdb025c23061856d2f6a2e780574177d3cc95d32cd04ba15c0e50ef6a9';

  final _password = TextEditingController();
  bool _unlocked = false;
  bool _showPassword = false;

  void _tryUnlock() {
    final hash = sha256.convert(utf8.encode(_password.text)).toString();
    if (hash == _passwordHash) {
      setState(() => _unlocked = true);
      _password.clear();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password salah. Coba lagi.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                const Icon(Icons.lock_open, size: 18),
                const SizedBox(width: 8),
                const Expanded(child: Text('Mode pengembang aktif')),
                TextButton.icon(
                  icon: const Icon(Icons.lock, size: 18),
                  label: const Text('Kunci lagi'),
                  onPressed: () => setState(() => _unlocked = false),
                ),
              ],
            ),
          ),
          const Expanded(child: AddSkillTab()),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 48),
        const CircleAvatar(
          radius: 36,
          child: Icon(Icons.lock, size: 36),
        ),
        const SizedBox(height: 16),
        Text(
          'Menu Pengembang',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Menu Tambah Skill hanya untuk pengembang aplikasi ini. '
          'Masukkan password untuk membukanya.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _password,
          obscureText: !_showPassword,
          decoration: InputDecoration(
            labelText: 'Password pengembang',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                  _showPassword ? Icons.visibility_off : Icons.visibility),
              onPressed: () =>
                  setState(() => _showPassword = !_showPassword),
            ),
          ),
          onSubmitted: (_) => _tryUnlock(),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.lock_open),
          label: const Text('Buka Menu Tambah Skill'),
          onPressed: _tryUnlock,
        ),
      ],
    );
  }
}

/// Tab Sambungkan: panduan resmi menyambungkan Muse AI ke WhatsApp dan
/// Facebook. Koneksi sebenarnya dilakukan di halaman resmi Muse/Meta —
/// aplikasi ini hanya memandu langkahnya dan membuka halaman resminya.
/// Aplikasi ini TIDAK meminta kata sandi akun Muse pengguna.
class ConnectTab extends StatefulWidget {
  const ConnectTab({super.key});

  @override
  State<ConnectTab> createState() => _ConnectTabState();
}

class _ConnectTabState extends State<ConnectTab> {
  // Halaman resmi Muse untuk menyambungkan WhatsApp.
  static const String _waConnectUrl =
      'https://agent.meta.ai/connect/channel?service=whatsapp';
  // Pusat Akun Meta: tempat login & menyambungkan Facebook ke Muse.
  static const String _fbConnectUrl = 'https://accountscenter.meta.com/';
  // Aplikasi Muse resmi.
  static const String _museUrl = 'https://muse.ai';

  Set<String> _done = {};

  static const List<String> _waSteps = [
    'Ketuk tombol "Sambungkan WhatsApp" di bawah.',
    'Di halaman resmi Muse, ikuti langkah penautan yang tampil (pindai kode / ketuk tombol hubungkan).',
    'Selesai — chat Muse muncul di WhatsApp Anda, dan Anda bisa mengobrol dengan Muse seperti biasa.',
  ];

  static const List<String> _fbSteps = [
    'Masuk (login) terlebih dahulu ke akun Facebook Anda.',
    'Ketuk tombol "Sambungkan Facebook" di bawah untuk membuka Pusat Akun Meta.',
    'Setujui penyambungan akun Facebook Anda ke Muse.',
    'Selesai — Muse dapat membantu urusan Facebook Anda, dan setiap tindakan atas nama Anda tetap meminta persetujuan Anda.',
  ];

  @override
  void initState() {
    super.initState();
    _loadDone();
  }

  Future<void> _loadDone() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _done = (prefs.getStringList('connect_done') ?? []).toSet();
    });
  }

  Future<void> _toggle(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (value) {
        _done.add(key);
      } else {
        _done.remove(key);
      }
    });
    await prefs.setStringList('connect_done', _done.toList());
  }

  Widget _stepList(String prefix, List<String> steps) {
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          CheckboxListTile(
            value: _done.contains('$prefix-$i'),
            onChanged: (v) => _toggle('$prefix-$i', v ?? false),
            title: Text('Langkah ${i + 1}: ${steps[i]}'),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Sambungkan Muse AI',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Sambungkan Muse ke WhatsApp dan Facebook Anda agar bisa '
          'mengobrol dan bekerja langsung dari sana. Penyambungan '
          'dilakukan di halaman resmi Muse/Meta — aplikasi ini '
          'memandu langkahnya dan membuka halaman resminya untuk Anda.',
        ),
        const SizedBox(height: 8),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Penting: aplikasi ini tidak pernah meminta kata sandi '
              'akun Muse Anda. Jangan masukkan kata sandi Muse di '
              'aplikasi mana pun selain Muse resmi.',
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Muse ke WhatsApp',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Setelah tersambung, Anda bisa chat dengan Muse langsung '
          'dari WhatsApp — kirim pesan, foto, dokumen, dan pesan suara.',
        ),
        _stepList('wa', _waSteps),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.chat),
          label: const Text('Sambungkan WhatsApp'),
          onPressed: () => launchUrl(Uri.parse(_waConnectUrl),
              mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 32),
        Text(
          'Muse ke Facebook',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Untuk Facebook, Anda harus login terlebih dahulu. '
          'Penyambungan dilakukan lewat Pusat Akun Meta.',
        ),
        _stepList('fb', _fbSteps),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.facebook),
          label: const Text('Sambungkan Facebook'),
          onPressed: () => launchUrl(Uri.parse(_fbConnectUrl),
              mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: const Text('Buka Muse Resmi'),
          onPressed: () => launchUrl(Uri.parse(_museUrl),
              mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 32),
        Text(
          'Pembaruan Aplikasi',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Versi aplikasi ini: v$kAppVersion. Bila ada versi baru, '
          'aplikasi menampilkan pemberitahuan "Pembaruan Tersedia" — '
          'pilih Perbarui untuk mengunduh APK terbaru, atau Lewati '
          'untuk tetap memakai versi ini.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.system_update),
          label: const Text('Cek Pembaruan'),
          onPressed: () => checkForAppUpdate(context, manual: true),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.download),
          label: const Text('Unduh Versi Terbaru'),
          onPressed: () => launchUrl(Uri.parse(kPermanentDownloadUrl),
              mode: LaunchMode.externalApplication),
        ),
      ],
    );
  }
}
