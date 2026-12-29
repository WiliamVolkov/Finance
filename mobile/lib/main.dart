import 'dart:async';
import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';

const bg = Color(0xFF080D16);
const panel = Color(0xFF111A28);
const panel2 = Color(0xFF172235);
const green = Color(0xFF20D6A0);
const red = Color(0xFFFF647C);
const muted = Color(0xFF8492A8);
const accent = Color(0xFF6C8CFF);

void main() => runApp(const NexusApp());

class NexusApp extends StatelessWidget {
  const NexusApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'NEXUS INVEST',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(primary: accent, surface: panel),
      fontFamily: 'Roboto',
      useMaterial3: true,
    ),
    home: const MainShell(),
  );
}

class Api {
  static Uri uri(String path) => Uri.parse('${AppConfig.apiBaseUrl}$path');
  static Future<Map<String, dynamic>> get(String path) async {
    final r = await http.get(uri(path)).timeout(const Duration(seconds: 18));
    final data = jsonDecode(r.body);
    if (r.statusCode >= 400) throw Exception(data['error'] ?? 'Error de conexión');
    return Map<String, dynamic>.from(data);
  }
  static Future<String> chat(String message, List<Map<String,String>> history) async {
    final r = await http.post(uri('/api/chat'),
      headers: {'Content-Type':'application/json'},
      body: jsonEncode({'message':message,'history':history}),
    ).timeout(const Duration(seconds: 50));
    final data = jsonDecode(r.body);
    if (r.statusCode >= 400) throw Exception(data['error'] ?? 'Error de IA');
    return data['answer'] ?? 'Sin respuesta.';
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override State<MainShell> createState() => _MainShellState();
}
class _MainShellState extends State<MainShell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [const MarketPage(), const WatchPage(), const PortfolioPage(), const ChatPage()];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        backgroundColor: panel,
        indicatorColor: accent.withOpacity(.18),
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.candlestick_chart_outlined), label: 'Mercado'),
          NavigationDestination(icon: Icon(Icons.star_border), label: 'Favoritos'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), label: 'Cartera'),
          NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'NEXUS AI'),
        ],
      ),
    );
  }
}

String money(dynamic v) => v == null ? '--' : NumberFormat.currency(locale:'en_US', symbol:'\$').format((v as num).toDouble());
String pct(dynamic v) => v == null ? '--' : '${(v as num) >= 0 ? '+' : ''}${(v as num).toStringAsFixed(2)}%';
Color movement(dynamic v) => (v is num && v < 0) ? red : green;

class MarketPage extends StatefulWidget {
  const MarketPage({super.key});
  @override State<MarketPage> createState() => _MarketPageState();
}
class _MarketPageState extends State<MarketPage> {
  Map<String,dynamic>? data;
  String? error;
  bool loading = true;
  Timer? timer;
  @override void initState() { super.initState(); load(); timer = Timer.periodic(const Duration(seconds:45), (_) => load()); }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> load() async {
    try {
      final d = await Api.get('/api/market/overview');
      if (mounted) setState(() { data=d; error=null; loading=false; });
    } catch(e) { if(mounted) setState(() { error=e.toString().replaceFirst('Exception: ',''); loading=false; }); }
  }
  @override Widget build(BuildContext context) {
    final quotes = (data?['quotes'] as List? ?? []).cast<Map>();
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(18,18,18,28), children: [
        Row(children: [
          Container(width:38,height:38,decoration:BoxDecoration(color:accent.withOpacity(.18),borderRadius:BorderRadius.circular(12)),child:const Icon(Icons.insights,color:accent)),
          const SizedBox(width:10),
          const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('NEXUS INVEST',style:TextStyle(fontWeight:FontWeight.w900,letterSpacing:1.3,fontSize:16)),
            Text('MERCADOS FINANCIEROS',style:TextStyle(color:muted,fontSize:9,letterSpacing:1.6)),
          ]),
          const Spacer(), IconButton(onPressed:load,icon:const Icon(Icons.refresh,color:muted)),
        ]),
        const SizedBox(height:24),
        Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF1C3151),Color(0xFF142034)]),borderRadius:BorderRadius.circular(20),border:Border.all(color:accent.withOpacity(.25))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('TU CENTRO DE MERCADO',style:TextStyle(color:Color(0xFFB7C9E8),fontSize:10,letterSpacing:1.5,fontWeight:FontWeight.bold)),
          const SizedBox(height:12),
          const Text('Observa. Analiza.\nDecide con información.',style:TextStyle(fontSize:23,fontWeight:FontWeight.w800,height:1.2)),
          const SizedBox(height:12),
          Row(children:[const Icon(Icons.circle,size:7,color:green),const SizedBox(width:7),Text(loading?'Conectando con el mercado':error!=null?'Conexión pendiente':'Datos recibidos · USD',style:const TextStyle(color:Color(0xFFB7C9E8),fontSize:11))]),
        ])),
        const SizedBox(height:22),
        const SectionTitle('ACCIONES DESTACADAS','Seguimiento de mercado'),
        if(loading && quotes.isEmpty) const Padding(padding:EdgeInsets.all(30),child:Center(child:CircularProgressIndicator()))
        else if(error!=null && quotes.isEmpty) ErrorPanel(message:error!,onRetry:load)
        else ...quotes.map((q)=>QuoteTile(q:Map<String,dynamic>.from(q))),
        const SizedBox(height:18),
        const Text('Las cotizaciones pueden estar sujetas a límites, horario bursátil y condiciones del proveedor.',style:TextStyle(color:muted,fontSize:10,height:1.4)),
      ]),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title, subtitle;
  const SectionTitle(this.title,this.subtitle,{super.key});
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(bottom:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w800,letterSpacing:.5)),const SizedBox(height:3),Text(subtitle,style:const TextStyle(color:muted,fontSize:11))]));
}
class QuoteTile extends StatelessWidget {
  final Map<String,dynamic> q;
  const QuoteTile({super.key,required this.q});
  @override Widget build(BuildContext context) {
    final c=movement(q['changePercent']);
    return Container(margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.symmetric(horizontal:13,vertical:13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:Colors.white.withOpacity(.035))),child:Row(children:[
      Container(width:39,height:39,alignment:Alignment.center,decoration:BoxDecoration(color:panel2,borderRadius:BorderRadius.circular(12)),child:Text((q['symbol']??'?').toString().substring(0,1),style:const TextStyle(fontWeight:FontWeight.bold,color:accent))),
      const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(q['symbol']??'',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:13)),Text(q['name']??'',style:const TextStyle(color:muted,fontSize:10))])),
      Column(crossAxisAlignment:CrossAxisAlignment.end,children:[Text(money(q['price']),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:13)),const SizedBox(height:4),Text(pct(q['changePercent']),style:TextStyle(color:c,fontWeight:FontWeight.bold,fontSize:11))]),
    ]));
  }
}
class ErrorPanel extends StatelessWidget {
  final String message; final VoidCallback onRetry;
  const ErrorPanel({super.key,required this.message,required this.onRetry});
  @override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Text(message,style:const TextStyle(color:red,fontSize:12)),TextButton(onPressed:onRetry,child:const Text('Reintentar'))]));
}

class WatchPage extends StatefulWidget { const WatchPage({super.key}); @override State<WatchPage> createState()=>_WatchPageState(); }
class _WatchPageState extends State<WatchPage> {
  final List<String> defaults=['AAPL','MSFT','NVDA','TSLA','AMZN'];
  List<String> symbols=[];
  @override void initState(){super.initState();load();}
  Future<void> load() async {final p=await SharedPreferences.getInstance();setState(()=>symbols=p.getStringList('watch')??defaults);}
  Future<void> save() async {final p=await SharedPreferences.getInstance();await p.setStringList('watch',symbols);}
  Future<void> add() async {final c=TextEditingController();final s=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(backgroundColor:panel,title:const Text('Agregar símbolo'),content:TextField(controller:c,autocorrect:false,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(hintText:'Ej. AAPL')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),TextButton(onPressed:()=>Navigator.pop(ctx,c.text.trim().toUpperCase()),child:const Text('Agregar'))]));if(s!=null&&s.isNotEmpty&&!symbols.contains(s)){setState(()=>symbols.add(s));save();}}
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(18),children:[Row(children:[const Expanded(child:Text('FAVORITOS',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),IconButton(onPressed:add,icon:const Icon(Icons.add_circle,color:accent))]),const Text('Tus símbolos guardados en este dispositivo.',style:TextStyle(color:muted,fontSize:12)),const SizedBox(height:18),...symbols.map((s)=>WatchQuote(symbol:s,onRemove:(){setState(()=>symbols.remove(s));save();}))]);
}
class WatchQuote extends StatefulWidget {final String symbol;final VoidCallback onRemove;const WatchQuote({super.key,required this.symbol,required this.onRemove});@override State<WatchQuote> createState()=>_WatchQuoteState();}
class _WatchQuoteState extends State<WatchQuote>{Map<String,dynamic>? q;String? error;@override void initState(){super.initState();load();}Future<void>load()async{try{final d=await Api.get('/api/quote/${widget.symbol}');if(mounted)setState(()=>q=d);}catch(e){if(mounted)setState(()=>error=e.toString());}}@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.symbol,style:const TextStyle(fontWeight:FontWeight.bold)),Text(q==null?(error??'Cargando…'):money(q!['price']),style:const TextStyle(color:muted,fontSize:12))])),if(q!=null)Text(pct(q!['changePercent']),style:TextStyle(color:movement(q!['changePercent']),fontWeight:FontWeight.bold)),IconButton(onPressed:widget.onRemove,icon:const Icon(Icons.close,color:muted,size:18))]));}

class PortfolioPage extends StatefulWidget {const PortfolioPage({super.key});@override State<PortfolioPage> createState()=>_PortfolioPageState();}
class _PortfolioPageState extends State<PortfolioPage>{
  List<Map<String,dynamic>> holdings=[];
  @override void initState(){super.initState();load();}
  Future<void>load()async{final p=await SharedPreferences.getInstance();final raw=p.getString('holdings');if(raw!=null)setState(()=>holdings=List<Map<String,dynamic>>.from(jsonDecode(raw).map((e)=>Map<String,dynamic>.from(e))));}
  Future<void>save()async{final p=await SharedPreferences.getInstance();await p.setString('holdings',jsonEncode(holdings));}
  Future<void>add()async{final symbol=TextEditingController(),shares=TextEditingController(),cost=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(backgroundColor:panel,title:const Text('Nueva posición'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:symbol,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'Símbolo (AAPL)')),TextField(controller:shares,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Cantidad de acciones')),TextField(controller:cost,keyboardType:const TextInputType.number,decoration:const InputDecoration(labelText:'Precio promedio USD'))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Guardar'))]));if(ok==true&&symbol.text.isNotEmpty&&(double.tryParse(shares.text)??0)>0&&(double.tryParse(cost.text)??0)>0){setState(()=>holdings.add({'symbol':symbol.text.toUpperCase(),'shares':double.parse(shares.text),'cost':double.parse(cost.text)}));save();}}
  @override Widget build(BuildContext context){final total=holdings.fold<double>(0,(s,h)=>s+(h['shares'] as num)*(h['cost'] as num));return ListView(padding:const EdgeInsets.all(18),children:[Row(children:[const Expanded(child:Text('MI CARTERA',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),IconButton(onPressed:add,icon:const Icon(Icons.add_circle,color:accent))]),Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('COSTO REGISTRADO',style:TextStyle(color:muted,fontSize:10,letterSpacing:1.2)),const SizedBox(height:8),Text(money(total),style:const TextStyle(fontSize:27,fontWeight:FontWeight.w900)),const Text('USD · Valor ingresado manualmente',style:TextStyle(color:muted,fontSize:10))])),const SizedBox(height:18),const Text('POSICIONES',style:TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:10),if(holdings.isEmpty)const Text('Todavía no agregaste inversiones.',style:TextStyle(color:muted,fontSize:12)),...holdings.asMap().entries.map((e)=>ListTile(contentPadding:EdgeInsets.zero,title:Text(e.value['symbol']),subtitle:Text('${e.value['shares']} acciones · costo medio ${money(e.value['cost'])}'),trailing:IconButton(onPressed:(){setState(()=>holdings.removeAt(e.key));save();},icon:const Icon(Icons.delete_outline,color:muted))))]);}
}

class ChatPage extends StatefulWidget {const ChatPage({super.key});@override State<ChatPage> createState()=>_ChatPageState();}
class _ChatPageState extends State<ChatPage>{
  final controller=TextEditingController();final scroll=ScrollController();
  final List<Map<String,String>> messages=[{'role':'assistant','content':'Hola. Soy NEXUS AI. Puedo ayudarte a entender empresas, comparar riesgos y aprender sobre inversión. ¿Qué te gustaría analizar?'}];
  bool sending=false;
  Future<void>send()async{final text=controller.text.trim();if(text.isEmpty||sending)return;controller.clear();setState((){messages.add({'role':'user','content':text});sending=true;});try{final history=messages.take(messages.length-1).skip(1).toList();final answer=await Api.chat(text,history);if(mounted)setState(()=>messages.add({'role':'assistant','content':answer}));}catch(e){if(mounted)setState(()=>messages.add({'role':'assistant','content':'No pude responder: ${e.toString().replaceFirst('Exception: ','')}'}));}finally{if(mounted)setState(()=>sending=false);}}
  @override Widget build(BuildContext context)=>Column(children:[Padding(padding:const EdgeInsets.fromLTRB(18,18,18,12),child:Row(children:[Container(width:40,height:40,decoration:BoxDecoration(color:accent.withOpacity(.17),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.auto_awesome,color:accent)),const SizedBox(width:10),const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('NEXUS AI',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),Text('ASISTENTE DE MERCADO',style:TextStyle(color:muted,fontSize:9,letterSpacing:1.2))])])),Expanded(child:ListView.builder(controller:scroll,padding:const EdgeInsets.all(16),itemCount:messages.length,itemBuilder:(ctx,i){final m=messages[i];final user=m['role']=='user';return Align(alignment:user?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:310),margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:user?const Color(0xFF263A60):panel,borderRadius:BorderRadius.circular(16)),child:Text(m['content']??'',style:const TextStyle(fontSize:13,height:1.45))));})),if(sending)const Padding(padding:EdgeInsets.only(left:18,bottom:8),child:Align(alignment:Alignment.centerLeft,child:Text('NEXUS está analizando…',style:TextStyle(color:muted,fontSize:11)))),Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:Row(children:[Expanded(child:TextField(controller:controller,minLines:1,maxLines:4,onSubmitted:(_)=>send(),decoration:InputDecoration(hintText:'Pregunta sobre el mercado…',filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide.none),contentPadding:const EdgeInsets.symmetric(horizontal:15,vertical:12)))),const SizedBox(width:8),IconButton.filled(onPressed:sending?null:send,style:IconButton.styleFrom(backgroundColor:accent),icon:const Icon(Icons.arrow_upward))]))]);
}
