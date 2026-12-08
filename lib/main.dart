import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const KuranTabletApp());
}

class KuranTabletApp extends StatelessWidget {
  const KuranTabletApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Kur\'an-ı Kerim',
      theme: ThemeData(
        primarySwatch: Colors.teal,
        scaffoldBackgroundColor: const Color(0xFFFBF8F1), // Göz yormayan krem sayfa rengi
      ),
      home: const MushafSayfasi(),
    );
  }
}

class MushafSayfasi extends StatefulWidget {
  const MushafSayfasi({super.key});

  @override
  State<MushafSayfasi> createState() => _MushafSayfasiState();
}

class _MushafSayfasiState extends State<MushafSayfasi> {
  late PageController _pageController;
  final AudioPlayer _audioPlayer = AudioPlayer();

  int _mevcutSayfa = 1;
  double _arapcaPunto = 34.0;
  double _mealPunto = 22.0;
  int? _calinanAyetGenelNo;

  // Çekilen sayfaları hafızada tutarak tekrar internet harcamasını önler
  final Map<int, List<Map<String, dynamic>>> _sayfaOnbellegi = {};

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _ayarlariYukle();
  }

  // Son kalınan sayfayı ve yazı boyutunu hafızadan yükle
  Future<void> _ayarlariYukle() async {
    final prefs = await SharedPreferences.getInstance();
    int kayitliSayfa = prefs.getInt('son_sayfa') ?? 1;
    double kayitliArapca = prefs.getDouble('arapca_punto') ?? 34.0;
    double kayitliMeal = prefs.getDouble('meal_punto') ?? 22.0;

    setState(() {
      _mevcutSayfa = kayitliSayfa;
      _arapcaPunto = kayitliArapca;
      _mealPunto = kayitliMeal;
    });

    if (_pageController.hasClients) {
      _pageController.jumpToPage(kayitliSayfa - 1);
    } else {
      _pageController = PageController(initialPage: kayitliSayfa - 1);
    }
  }

  // Sayfa çevrildikçe otomatik kaydet
  Future<void> _sayfayiKaydet(int sayfaNo) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('son_sayfa', sayfaNo);
  }

  // Yazı boyutlarını kaydet
  Future<void> _puntoDegistir(double fark) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _arapcaPunto = (_arapcaPunto + fark).clamp(24.0, 56.0);
      _mealPunto = (_mealPunto + fark).clamp(16.0, 42.0);
    });
    await prefs.setDouble('arapca_punto', _arapcaPunto);
    await prefs.setDouble('meal_punto', _mealPunto);
  }

  // Sayıyı Arapça rakamlara çevirme (Örn: 25 -> ٢٥)
  String _arapcaRakamYap(int sayi) {
    const bati = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const arapca = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    String sonuc = sayi.toString();
    for (int i = 0; i < bati.length; i++) {
      sonuc = sonuc.replaceAll(bati[i], arapca[i]);
    }
    return sonuc;
  }

  // 604 Sayfanın tamamını otomatik çeken fonksiyon (Arapça + Diyanet Meali)
  Future<List<Map<String, dynamic>>> _sayfaVerisiniGetir(int sayfaNo) async {
    if (_sayfaOnbellegi.containsKey(sayfaNo)) {
      return _sayfaOnbellegi[sayfaNo]!;
    }

    final arapcaUrl = Uri.parse('https://alquran.cloud');
    final mealUrl = Uri.parse('https://alquran.cloud');

    final yanitlar = await Future.wait([http.get(arapcaUrl), http.get(mealUrl)]);

    if (yanitlar[0].statusCode == 200 && yanitlar[1].statusCode == 200) {
      final arapcaJson = jsonDecode(yanitlar[0].body)['data']['ayahs'] as List;
      final mealJson = jsonDecode(yanitlar[1].body)['data']['ayahs'] as List;

      List<Map<String, dynamic>> birlesikAyetler = [];
      for (int i = 0; i < arapcaJson.length; i++) {
        int genelAyetNo = arapcaJson[i]['number']; // 1 ile 6236 arası eşsiz ayet numarası
        int sureNo = arapcaJson[i]['surah']['number'];
        String sureAdi = arapcaJson[i]['surah']['name'];
        int ayetNo = arapcaJson[i]['numberInSurah'];

        birlesikAyetler.add({
          'genelNo': genelAyetNo,
          'sureNo': sureNo,
          'sureAdi': sureAdi,
          'ayetNo': ayetNo,
          'arapca': '${arapcaJson[i]['text']} ﴿${_arapcaRakamYap(ayetNo)}﴾',
          'meal': '$ayetNo. ${mealJson[i]['text']}',
          'sesUrl': 'https://islamic.network',
        });
      }

      _sayfaOnbellegi[sayfaNo] = birlesikAyetler;
      return birlesikAyetler;
    } else {
      throw Exception('Sayfa yüklenemedi. İnternet bağlantınızı kontrol edin.');
    }
  }

  // Seçilen ayeti doğru telaffuzla sesli okuma
  Future<void> _ayetiSesliOku(String url, int genelNo) async {
    try {
      if (_calinanAyetGenelNo == genelNo && _audioPlayer.playing) {
        await _audioPlayer.stop();
        setState(() => _calinanAyetGenelNo = null);
        return;
      }
      setState(() => _calinanAyetGenelNo = genelNo);
      await _audioPlayer.setUrl(url);
      await _audioPlayer.play();
      _audioPlayer.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          if (mounted) setState(() => _calinanAyetGenelNo = null);
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ses oynatılamadı. İnternet bağlantınızı kontrol edin.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.teal.shade800,
        toolbarHeight: 68,
        // Sol tarafta yazı küçültme butonu
        leading: IconButton(
          icon: const Icon(Icons.text_decrease, color: Colors.white, size: 30),
          tooltip: 'Yazıyı Küçült',
          onPressed: () => _puntoDegistir(-3.0),
        ),
        // Ortada hem normal sayı hem Arapça sayı ile sayfa numarası
        title: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.teal.shade900,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Sayfa: $_mevcutSayfa   |   صفحة: ${_arapcaRakamYap(_mevcutSayfa)}',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ),
        // Sağ tarafta yazı büyütme butonu
        actions: [
          IconButton(
            icon: const Icon(Icons.text_increase, color: Colors.white, size: 30),
            tooltip: 'Yazıyı Büyüt',
            onPressed: () => _puntoDegistir(3.0),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // Sağdan sola Mushaf sayfa çevirme
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: PageView.builder(
          controller: _pageController,
          itemCount: 604,
          onPageChanged: (index) {
            int yeniSayfa = index + 1;
            _audioPlayer.stop();
            setState(() {
              _mevcutSayfa = yeniSayfa;
              _calinanAyetGenelNo = null;
            });
            _sayfayiKaydet(yeniSayfa); // Kalınan sayfayı anında hafızaya kaydet
          },
          itemBuilder: (context, index) {
            int sayfaNo = index + 1;

            return FutureBuilder<List<Map<String, dynamic>>>(
              future: _sayfaVerisiniGetir(sayfaNo),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(color: Colors.teal),
                        SizedBox(height: 16),
                        Text('Sayfa yükleniyor...', style: TextStyle(fontSize: 20)),
                      ],
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.wifi_off, size: 60, color: Colors.redAccent),
                          const SizedBox(height: 16),
                          Text(
                            'Sayfa yüklenemedi.\nİnternet bağlantınızı kontrol edip tekrar deneyin.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 20),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: () => setState(() {}),
                            child: const Text('Tekrar Dene', style: TextStyle(fontSize: 18)),
                          )
                        ],
                      ),
                    ),
                  );
                }

                final ayetler = snapshot.data!;

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: ayetler.length,
                  itemBuilder: (context, ayetIndex) {
                    final ayet = ayetler[ayetIndex];
                    final bool suAnCaliniyor = _calinanAyetGenelNo == ayet['genelNo'];

                    return Card(
