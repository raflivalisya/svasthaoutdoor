import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final currency = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
String formatDate(String value) => DateFormat('dd MMM yyyy', 'id_ID').format(DateTime.parse(value));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID', null);
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  runApp(const SvasthaAdminApp());
}

class SvasthaAdminApp extends StatelessWidget {
  const SvasthaAdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Svastha Outdoor Admin',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF167348)),
          scaffoldBackgroundColor: const Color(0xFFF6F8F7),
          cardTheme: CardThemeData(elevation: 0, color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE7ECE9)))),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE1E9E4))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE1E9E4))),
          ),
        ),
        home: supabaseUrl.isEmpty || supabaseAnonKey.isEmpty
            ? const ConfigurationPage()
            : const AuthGate(),
      );
}

class ConfigurationPage extends StatelessWidget {
  const ConfigurationPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.settings_outlined, size: 52),
              SizedBox(height: 14),
              Text('Konfigurasi Supabase belum tersedia', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              SizedBox(height: 8),
              Text('Jalankan aplikasi dengan --dart-define=SUPABASE_URL=... dan --dart-define=SUPABASE_ANON_KEY=...', textAlign: TextAlign.center),
            ]),
          ),
        ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = client.auth.currentSession;
        if (session == null) return const LoginPage();
        return FutureBuilder<Map<String, dynamic>?>(
          future: client.from('profiles').select().eq('id', session.user.id).maybeSingle(),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState != ConnectionState.done) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            final profile = profileSnapshot.data;
            if (profile == null || !['admin', 'super_admin'].contains(profile['role'])) {
              return const AccessDeniedPage();
            }
            return AdminHome(profile: profile);
          },
        );
      },
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool loading = false;
  String? error;

  @override
  void dispose() { email.dispose(); password.dispose(); super.dispose(); }

  Future<void> signIn() async {
    if (email.text.trim().isEmpty || password.text.isEmpty) return;
    setState(() { loading = true; error = null; });
    try {
      await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = 'Gagal masuk: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Icon(Icons.terrain, color: Color(0xFF167348), size: 46),
                    const SizedBox(height: 10),
                    const Text('SVASTHA OUTDOOR', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: Color(0xFF167348))),
                    const SizedBox(height: 5),
                    Text('Admin App', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 28),
                    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email admin', prefixIcon: Icon(Icons.email_outlined))),
                    const SizedBox(height: 14),
                    TextField(controller: password, obscureText: true, onSubmitted: (_) => signIn(), decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline))),
                    if (error != null) ...[const SizedBox(height: 12), Text(error!, style: const TextStyle(color: Colors.red))],
                    const SizedBox(height: 20),
                    FilledButton.icon(onPressed: loading ? null : signIn, icon: const Icon(Icons.login), label: Text(loading ? 'Memproses...' : 'Masuk')),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

class AccessDeniedPage extends StatelessWidget {
  const AccessDeniedPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.shield_outlined, size: 50, color: Colors.orange), const SizedBox(height: 14),
    const Text('Akun belum memiliki akses admin', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8), const Text('Hubungi pemilik Svastha Outdoor untuk mengaktifkan peran admin.', textAlign: TextAlign.center),
    const SizedBox(height: 20), OutlinedButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text('Keluar')),
  ]))));
}

class AdminHome extends StatefulWidget {
  const AdminHome({super.key, required this.profile});
  final Map<String, dynamic> profile;
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int index = 0;
  late final pages = <Widget>[
    DashboardPage(),
    OrdersPage(),
    ProductsPage(),
    TeamPage(currentRole: widget.profile['role'] as String? ?? 'admin'),
  ];
  final titles = ['Dashboard', 'Pesanan', 'Produk', 'Admin'];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(titles[index], style: const TextStyle(fontWeight: FontWeight.w800)), Text(widget.profile['full_name']?.toString().isNotEmpty == true ? widget.profile['full_name'].toString() : 'Svastha Outdoor', style: const TextStyle(fontSize: 11, color: Colors.grey))]),
          actions: [IconButton(tooltip: 'Keluar', onPressed: () => Supabase.instance.client.auth.signOut(), icon: const Icon(Icons.logout))],
        ),
        body: IndexedStack(index: index, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (value) => setState(() => index = value),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.space_dashboard_outlined), selectedIcon: Icon(Icons.space_dashboard), label: 'Ringkasan'),
            NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Pesanan'),
            NavigationDestination(icon: Icon(Icons.backpack_outlined), selectedIcon: Icon(Icons.backpack), label: 'Produk'),
            NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'Admin'),
          ],
        ),
      );
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Future<Map<String, dynamic>> load() async {
    final client = Supabase.instance.client;
    final orders = await client.from('orders').select('id,payment_amount,amount_paid,payment_status,order_status,created_at,order_code,customer_name').order('created_at', ascending: false).limit(100);
    final products = await client.from('products').select('id,is_active');
    final revenue = orders.fold<num>(0, (sum, o) => sum + (o['amount_paid'] as num? ?? 0));
    final pending = orders.where((o) => ['pending', 'pending_verification', 'waiting_proof'].contains(o['order_status']) || ['pending_verification','waiting_proof'].contains(o['payment_status'])).length;
    return {'orders': orders, 'revenue': revenue, 'pending': pending, 'products': products.where((p) => p['is_active'] == true).length};
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: load(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return ErrorView(error: snapshot.error.toString(), onRetry: () => setState(() {}));
          final data = snapshot.data!;
          final orders = data['orders'] as List;
          return RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              const Text('Ringkasan operasional', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 5), const Text('Pantau transaksi dan penyewaan terbaru.'),
              const SizedBox(height: 18),
              GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.35, children: [
                StatTile(icon: Icons.wallet_outlined, title: 'Pendapatan lunas', value: currency.format(data['revenue'])),
                StatTile(icon: Icons.receipt_long, title: 'Total pesanan', value: '${orders.length}'),
                StatTile(icon: Icons.pending_actions, title: 'Perlu ditinjau', value: '${data['pending']}'),
                StatTile(icon: Icons.inventory_2_outlined, title: 'Produk aktif', value: '${data['products']}'),
              ]),
              const SizedBox(height: 22), const Text('Pesanan terbaru', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (orders.isEmpty) const EmptyView(message: 'Belum ada pesanan masuk.'),
              ...orders.take(8).map((order) => OrderSummaryCard(order: Map<String, dynamic>.from(order), onTap: () {})),
            ]),
          );
        },
      );
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.icon, required this.title, required this.value});
  final IconData icon; final String title; final String value;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
    Icon(icon, color: Theme.of(context).colorScheme.primary), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)), Text(title, style: const TextStyle(fontSize: 11, color: Colors.grey)),
  ])));
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  String filter = 'all';
  String search = '';
  Future<List<Map<String, dynamic>>> load() async {
    final rows = await Supabase.instance.client.from('orders').select('*,order_items(id,product_name,quantity,selected_size,price_per_day,line_total)').order('created_at', ascending: false).limit(300);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> showDetails(Map<String, dynamic> order) async {
    String orderStatus = order['order_status'] as String;
    String paymentStatus = order['payment_status'] as String;
    final amountPaidController = TextEditingController(text: (order['amount_paid'] ?? 0).toString());
    String? proofUrl;
    final path = order['payment_proof_path'] as String?;
    if (path != null && path.isNotEmpty) {
      final response = await Supabase.instance.client.storage.from('payment-proofs').createSignedUrl(path, 900);
      proofUrl = response;
    }
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
      title: Text('Pesanan ${order['order_code']}'),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        _detailLine('Pelanggan', '${order['customer_name']} · ${order['phone']}'),
        _detailLine('Pengambilan', '${order['pickup_location']} · ${formatDate(order['pickup_date'].toString())} ${order['pickup_time']}'),
        _detailLine('Pengembalian', formatDate(order['return_date'].toString())),
        _detailLine('Alamat', order['address']?.toString() ?? '—'),
        _detailLine('Total sewa', currency.format(order['total_amount'])),
        _detailLine('Tagihan awal', currency.format(order['payment_amount'])),
        _detailLine('Sudah diterima', currency.format(order['amount_paid'] ?? 0)),
        _detailLine('Sisa pembayaran', currency.format((order['total_amount'] as num) - ((order['amount_paid'] ?? 0) as num))),
        const Divider(), const Text('Daftar alat', style: TextStyle(fontWeight: FontWeight.bold)),
        ...((order['order_items'] as List? ?? []).map((item) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Expanded(child: Text('${item['product_name']} ${item['selected_size'] == null ? '' : '· Size ${item['selected_size']}'} × ${item['quantity']}')), Text(currency.format(item['line_total']))])))),
        const SizedBox(height: 12),
        if (proofUrl != null) OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(proofUrl!), mode: LaunchMode.externalApplication), icon: const Icon(Icons.receipt_long), label: const Text('Buka bukti pembayaran')) else const Text('Bukti pembayaran belum tersedia.', style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 12), const Text('Status pesanan', style: TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(initialValue: orderStatus, items: const [DropdownMenuItem(value:'pending',child:Text('Menunggu')),DropdownMenuItem(value:'confirmed',child:Text('Dikonfirmasi')),DropdownMenuItem(value:'ready_for_pickup',child:Text('Siap diambil')),DropdownMenuItem(value:'ongoing',child:Text('Sedang disewa')),DropdownMenuItem(value:'returned',child:Text('Dikembalikan')),DropdownMenuItem(value:'cancelled',child:Text('Dibatalkan'))], onChanged: (v) { if(v!=null) setDialogState(()=>orderStatus=v); }),
        const SizedBox(height: 10), const Text('Status pembayaran', style: TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(initialValue: paymentStatus, items: const [DropdownMenuItem(value:'waiting_proof',child:Text('Menunggu bukti')),DropdownMenuItem(value:'pending_verification',child:Text('Menunggu verifikasi')),DropdownMenuItem(value:'partially_paid',child:Text('DP / sebagian terverifikasi')),DropdownMenuItem(value:'paid',child:Text('Lunas')),DropdownMenuItem(value:'rejected',child:Text('Bukti ditolak')),DropdownMenuItem(value:'pay_on_pickup',child:Text('Cash saat ambil'))], onChanged: (v) { if(v!=null) setDialogState(()=>paymentStatus=v); }),
        const SizedBox(height: 10), TextField(controller: amountPaidController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Jumlah yang sudah diterima (Rp)')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')), FilledButton(onPressed: () async {
        try {
          final total = (order['total_amount'] as num).toDouble();
          var paid = double.tryParse(amountPaidController.text) ?? 0;
          if (paid < 0 || paid > total) throw Exception('Jumlah pembayaran tidak valid.');
          if (paymentStatus == 'paid' || paid >= total) { paid = total; paymentStatus = 'paid'; }
          if (paymentStatus == 'partially_paid' && (paid <= 0 || paid >= total)) throw Exception('Pembayaran sebagian harus lebih dari Rp 0 dan masih di bawah total sewa.');
          await Supabase.instance.client.from('orders').update({'order_status':orderStatus,'payment_status':paymentStatus,'amount_paid':paid,'updated_at':DateTime.now().toIso8601String()}).eq('id',order['id']);
          if (dialogContext.mounted) Navigator.pop(dialogContext);
          if (mounted) { ScaffoldMessenger.of(this.context).showSnackBar(const SnackBar(content: Text('Status pesanan diperbarui.'))); setState(() {}); }
        } catch(e) { if(dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e'))); }
      }, child: const Text('Simpan'))],
    )));
    amountPaidController.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: load(), builder: (context,snapshot) {
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError) return ErrorView(error:snapshot.error.toString(),onRetry:()=>setState((){}));
      final rows=(snapshot.data??[]).where((o) => (filter=='all'||o['order_status']==filter) && (search.isEmpty || ['order_code','customer_name','phone'].any((key)=>(o[key]??'').toString().toLowerCase().contains(search.toLowerCase())))).toList();
      return RefreshIndicator(onRefresh:() async=>setState((){}),child:ListView(padding:const EdgeInsets.all(14),children:[
        TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Cari kode, nama, nomor telepon'),onChanged:(v)=>setState(()=>search=v)),
        const SizedBox(height:10), DropdownButtonFormField<String>(initialValue:filter,decoration:const InputDecoration(labelText:'Filter status'),items:const [DropdownMenuItem(value:'all',child:Text('Semua status')),DropdownMenuItem(value:'pending',child:Text('Menunggu')),DropdownMenuItem(value:'confirmed',child:Text('Dikonfirmasi')),DropdownMenuItem(value:'ready_for_pickup',child:Text('Siap diambil')),DropdownMenuItem(value:'ongoing',child:Text('Sedang disewa')),DropdownMenuItem(value:'returned',child:Text('Dikembalikan')),DropdownMenuItem(value:'cancelled',child:Text('Dibatalkan'))],onChanged:(v)=>setState(()=>filter=v??'all')),
        const SizedBox(height:12), if(rows.isEmpty) const EmptyView(message:'Tidak ada pesanan yang cocok.'), ...rows.map((o)=>OrderSummaryCard(order:o,onTap:()=>showDetails(o))),
      ]));
    });
}

class OrderSummaryCard extends StatelessWidget {
  const OrderSummaryCard({super.key,required this.order,required this.onTap});
  final Map<String,dynamic> order;final VoidCallback onTap;
  @override
  Widget build(BuildContext context)=>Card(child:ListTile(onTap:onTap,contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:7),title:Text(order['order_code']?.toString()??'Pesanan',style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('${order['customer_name']??''} · ${order['phone']??''}\n${order['pickup_date']??''} · ${order['pickup_location']??''}',style:const TextStyle(height:1.5)),isThreeLine:true,trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[Text(currency.format(order['total_amount']),style:const TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:5),Text(order['payment_status']?.toString()??'',style:TextStyle(fontSize:10,color:Theme.of(context).colorScheme.primary))])));
}

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});
  @override
  State<ProductsPage> createState()=>_ProductsPageState();
}
class _ProductsPageState extends State<ProductsPage> {
  Future<List<Map<String,dynamic>>> load() async { final data=await Supabase.instance.client.from('products').select().order('created_at',ascending:false);return data.map((e)=>Map<String,dynamic>.from(e)).toList(); }
  Future<void> editProduct([Map<String,dynamic>? product]) async {
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>ProductEditorDialog(product:product));
    if(result==null)return;
    try {
      final id=result.remove('id');
      if(id==null){await Supabase.instance.client.from('products').insert(result);}else{await Supabase.instance.client.from('products').update(result).eq('id',id);}
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Produk berhasil disimpan.')));setState((){});}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Gagal menyimpan: $e')));}
  }
  Future<void> toggleProduct(Map<String,dynamic> product) async {
    try{await Supabase.instance.client.from('products').update({'is_active':!(product['is_active']==true),'updated_at':DateTime.now().toIso8601String()}).eq('id',product['id']);if(mounted)setState((){});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
  }
  @override
  Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:load(),builder:(context,snapshot){
    if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());if(snapshot.hasError)return ErrorView(error:snapshot.error.toString(),onRetry:()=>setState((){}));final items=snapshot.data??[];
    return RefreshIndicator(onRefresh:()async=>setState((){}),child:ListView(padding:const EdgeInsets.all(14),children:[
      FilledButton.icon(onPressed:()=>editProduct(),icon:const Icon(Icons.add),label:const Text('Tambah produk')),
      const SizedBox(height:12),if(items.isEmpty)const EmptyView(message:'Belum ada produk.'),
      ...items.map((p)=>Card(child:ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:13,vertical:5),leading:CircleAvatar(backgroundColor:Theme.of(context).colorScheme.primaryContainer,child:const Icon(Icons.backpack_outlined)),title:Text(p['name']??'',style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('${currency.format(p['price_per_day'])} / hari · Stok: ${p['stock_total']??'Belum diatur'}\n${p['is_active']==true?'Aktif':'Disembunyikan'}'),isThreeLine:true,trailing:PopupMenuButton<String>(onSelected:(v){if(v=='edit')editProduct(p);if(v=='toggle')toggleProduct(p);},itemBuilder:(_)=>[const PopupMenuItem(value:'edit',child:Text('Edit')),PopupMenuItem(value:'toggle',child:Text(p['is_active']==true?'Arsipkan':'Aktifkan'))])))),
    ]));
  });
}

class ProductEditorDialog extends StatefulWidget {
  const ProductEditorDialog({super.key,this.product});final Map<String,dynamic>? product;
  @override
  State<ProductEditorDialog> createState()=>_ProductEditorDialogState();
}
class _ProductEditorDialogState extends State<ProductEditorDialog>{
  late final TextEditingController name;
  late final TextEditingController category;
  late final TextEditingController description;
  late final TextEditingController price;
  late final TextEditingController stock;
  late final TextEditingController image;
  late final TextEditingController sizes;
  late bool hasSize;
  late bool active;
  String? error;
  @override
  void initState() {
    super.initState();
    final product = widget.product;
    name = TextEditingController(text: product?['name']?.toString() ?? '');
    category = TextEditingController(text: product?['category']?.toString() ?? '');
    description = TextEditingController(text: product?['description']?.toString() ?? '');
    price = TextEditingController(text: product?['price_per_day']?.toString() ?? '');
    stock = TextEditingController(text: product?['stock_total']?.toString() ?? '');
    image = TextEditingController(text: product?['image_url']?.toString() ?? '');
    sizes = TextEditingController(text: (product?['sizes'] as List? ?? []).join(', '));
    hasSize = product?['has_size'] == true;
    active = product?['is_active'] != false;
  }
  @override
  void dispose(){name.dispose();category.dispose();description.dispose();price.dispose();stock.dispose();image.dispose();sizes.dispose();super.dispose();}
  void save(){final cost=double.tryParse(price.text);if(name.text.trim().isEmpty||cost==null||cost<0){setState(()=>error='Nama dan harga produk wajib diisi dengan benar.');return;}final parsedSizes=sizes.text.split(',').map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList();if(hasSize&&parsedSizes.isEmpty){setState(()=>error='Masukkan pilihan ukuran.');return;}final stockValue=stock.text.trim().isEmpty?null:int.tryParse(stock.text.trim());if(stock.text.trim().isNotEmpty&&(stockValue==null||stockValue<0)){setState(()=>error='Stok harus berupa angka nol atau lebih.');return;}
    Navigator.pop(context,<String,dynamic>{if(widget.product!=null)'id':widget.product!['id'],'name':name.text.trim(),'category':category.text.trim().isEmpty?null:category.text.trim(),'description':description.text.trim().isEmpty?null:description.text.trim(),'price_per_day':cost,'stock_total':stockValue,'image_url':image.text.trim().isEmpty?null:image.text.trim(),'has_size':hasSize,'sizes':hasSize?parsedSizes:[],'is_active':active,'updated_at':DateTime.now().toIso8601String()});}
  @override
  Widget build(BuildContext context)=>AlertDialog(title:Text(widget.product==null?'Tambah produk':'Edit produk'),content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:name,decoration:const InputDecoration(labelText:'Nama produk')),const SizedBox(height:10),TextField(controller:category,decoration:const InputDecoration(labelText:'Kategori')),const SizedBox(height:10),TextField(controller:price,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Harga per hari (Rp)')),const SizedBox(height:10),TextField(controller:stock,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Stok total (kosong = belum diatur)')),const SizedBox(height:10),TextField(controller:description,maxLines:2,decoration:const InputDecoration(labelText:'Deskripsi')),const SizedBox(height:10),TextField(controller:image,decoration:const InputDecoration(labelText:'URL gambar produk')),CheckboxListTile(value:hasSize,onChanged:(v)=>setState(()=>hasSize=v??false),contentPadding:EdgeInsets.zero,title:const Text('Memiliki pilihan ukuran')),if(hasSize)TextField(controller:sizes,decoration:const InputDecoration(labelText:'Ukuran, pisahkan dengan koma')),CheckboxListTile(value:active,onChanged:(v)=>setState(()=>active=v??false),contentPadding:EdgeInsets.zero,title:const Text('Tampilkan di katalog')),if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
  ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Batal')),FilledButton(onPressed:save,child:const Text('Simpan'))]);
}

class TeamPage extends StatefulWidget {
  const TeamPage({super.key,required this.currentRole});final String currentRole;
  @override
  State<TeamPage> createState()=>_TeamPageState();
}
class _TeamPageState extends State<TeamPage>{
  Future<List<Map<String,dynamic>>> load()async{final data=await Supabase.instance.client.from('profiles').select('id,full_name,email,role,created_at').inFilter('role',['admin','super_admin']).order('created_at');return data.map((e)=>Map<String,dynamic>.from(e)).toList();}
  Future<void> invite()async{
    final nameController=TextEditingController();final emailController=TextEditingController();
    final values=await showDialog<Map<String,String>>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Undang admin'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:nameController,decoration:const InputDecoration(labelText:'Nama lengkap')),const SizedBox(height:10),TextField(controller:emailController,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email'))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,{'name':nameController.text.trim(),'email':emailController.text.trim()}),child:const Text('Kirim undangan'))]));
    nameController.dispose();emailController.dispose();if(values==null||values['name']!.isEmpty||values['email']!.isEmpty)return;
    try{await Supabase.instance.client.functions.invoke('admin-invite',body:{'full_name':values['name'],'email':values['email']});if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Undangan admin berhasil dikirim.')));setState((){});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Gagal mengundang admin: $e')));}
  }
  @override
  Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:load(),builder:(context,snapshot){if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());if(snapshot.hasError)return ErrorView(error:snapshot.error.toString(),onRetry:()=>setState((){}));final admins=snapshot.data??[];return RefreshIndicator(onRefresh:()async=>setState((){}),child:ListView(padding:const EdgeInsets.all(14),children:[
    FilledButton.icon(onPressed:invite,icon:const Icon(Icons.person_add_alt_1),label:const Text('Undang admin baru')),const SizedBox(height:8),const Text('Undangan dikirim melalui Supabase Auth. Deploy Edge Function admin-invite terlebih dahulu.',style:TextStyle(fontSize:11,color:Colors.grey)),const SizedBox(height:12),...admins.map((p)=>Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.person_outline)),title:Text(p['full_name']??'Admin',style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('${p['email']??''}\n${p['role']}'),isThreeLine:true))),
  ]));});
}

Widget _detailLine(String label,String value)=>Padding(padding:const EdgeInsets.only(bottom:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(fontSize:11,color:Colors.grey)),const SizedBox(height:2),Text(value,style:const TextStyle(fontWeight:FontWeight.w600))]));

class EmptyView extends StatelessWidget {const EmptyView({super.key,required this.message});final String message;@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.all(28),child:Center(child:Column(children:[Icon(Icons.inbox_outlined,size:38,color:Colors.grey.shade400),const SizedBox(height:8),Text(message,style:const TextStyle(color:Colors.grey))])));}
class ErrorView extends StatelessWidget {const ErrorView({super.key,required this.error,required this.onRetry});final String error;final VoidCallback onRetry;@override Widget build(BuildContext context)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.error_outline,color:Colors.red,size:38),const SizedBox(height:10),Text(error,textAlign:TextAlign.center),const SizedBox(height:12),OutlinedButton.icon(onPressed:onRetry,icon:const Icon(Icons.refresh),label:const Text('Coba lagi'))])));}
