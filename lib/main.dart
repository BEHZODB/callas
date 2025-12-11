// A compact offline-first Challenge Club MVP demo.
// Uses shared_preferences for persistence to ensure this builds on Windows without Firebase.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:image_picker/image_picker.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await AppStorage.load();
  runApp(
    ChangeNotifierProvider.value(
      value: storage,
      child: ChallengeClubApp(),
    ),
  );
}

class AppStorage extends ChangeNotifier {
  SharedPreferences prefs;
  List<User> users = [];
  String? currentUserId;
  List<Challenge> challenges = [];
  Map<String, List<Proof>> proofs = {};

  AppStorage._(this.prefs);

  static Future<AppStorage> load() async {
    final prefs = await SharedPreferences.getInstance();
    final s = AppStorage._(prefs);
    s._load();
    return s;
  }

  void _load() {
    final u = prefs.getString('users_v1');
    if (u != null) {
      users = (jsonDecode(u) as List).map((e) => User.fromJson(e)).toList();
    }
    currentUserId = prefs.getString('current_user_v1');

    final ch = prefs.getString('challenges_v1');
    if (ch != null) {
      challenges = (jsonDecode(ch) as List).map((e) => Challenge.fromJson(e)).toList();
    }
    final pf = prefs.getString('proofs_v1');
    if (pf != null) {
      final m = jsonDecode(pf) as Map<String,dynamic>;
      proofs = m.map((k,v) => MapEntry(k, (v as List).map((e)=>Proof.fromJson(e)).toList()));
    }
  }

  Future<void> _save() async {
    await prefs.setString('users_v1', jsonEncode(users.map((u)=>u.toJson()).toList()));
    await prefs.setString('challenges_v1', jsonEncode(challenges.map((c)=>c.toJson()).toList()));
    final pf = proofs.map((k,v)=>MapEntry(k, v.map((p)=>p.toJson()).toList()));
    await prefs.setString('proofs_v1', jsonEncode(pf));
    if (currentUserId!=null) await prefs.setString('current_user_v1', currentUserId!);
  }

  User? get currentUser => users.firstWhere((u)=>u.id==currentUserId, orElse: ()=>null);

  User createUser(String nickname) {
    final u = User(id: Uuid().v4(), nickname: nickname, xp:0, coins:100, streak:0);
    users.add(u);
    currentUserId = u.id;
    _save();
    notifyListeners();
    return u;
  }

  void signOut() {
    currentUserId = null;
    _save();
    notifyListeners();
  }

  void updateUser(User u) {
    final i = users.indexWhere((x)=>x.id==u.id);
    if (i>=0) users[i]=u;
    _save();
    notifyListeners();
  }

  Challenge createChallenge(String title, String desc, String cat, int days) {
    final c = Challenge(id: Uuid().v4(), title: title, description: desc, category: cat, durationDays: days, creatorId: currentUser!.id, participants: [currentUser!.id], createdAt: DateTime.now());
    challenges.insert(0, c);
    proofs[c.id]=[];
    _save();
    notifyListeners();
    return c;
  }

  void joinChallenge(String id) {
    final c = challenges.firstWhere((x)=>x.id==id);
    final u = currentUser!;
    if (!c.participants.contains(u.id)) {
      c.participants.add(u.id);
      _save();
      notifyListeners();
    }
  }

  Future<void> submitProof(String challengeId, {String? note, XFile? image}) async {
    final u = currentUser!;
    final p = Proof(id: Uuid().v4(), userId: u.id, challengeId: challengeId, note: note, imagePath: image?.path, timestamp: DateTime.now());
    proofs[challengeId] ??= [];
    proofs[challengeId]!.add(p);
    u.xp += 10;
    u.coins += 2;
    // streak logic
    final today = DateTime.now();
    if (u.lastProofDate!=null) {
      final last = DateTime(u.lastProofDate!.year,u.lastProofDate!.month,u.lastProofDate!.day);
      final t = DateTime(today.year,today.month,today.day);
      if (last==t) {
        // already today
      } else if (last==t.subtract(Duration(days:1))) {
        u.streak +=1;
      } else {
        u.streak =1;
      }
    } else {
      u.streak =1;
    }
    u.lastProofDate = DateTime.now();
    updateUser(u);
    await _save();
    notifyListeners();
  }

  bool buyItem(String itemId, int price) {
    final u = currentUser!;
    if (u.coins < price) return false;
    u.coins -= price;
    u.ownedItems.add(itemId);
    updateUser(u);
    return true;
  }

  List<User> leaderboard() {
    final list = List<User>.from(users);
    list.sort((a,b)=>b.xp.compareTo(a.xp));
    return list;
  }

}

/* Models */
class User {
  String id;
  String nickname;
  int xp;
  int coins;
  int streak;
  DateTime? lastProofDate;
  List<String> ownedItems;
  User({required this.id, required this.nickname, this.xp=0, this.coins=0, this.streak=0, this.lastProofDate, List<String>? ownedItems}): ownedItems = ownedItems ?? [];
  factory User.fromJson(Map<String,dynamic> j) => User(
    id: j['id'], nickname: j['nickname'], xp: j['xp'] ?? 0, coins: j['coins'] ?? 0, streak: j['streak'] ?? 0,
    lastProofDate: j['lastProofDate']!=null? DateTime.parse(j['lastProofDate']):null,
    ownedItems: List<String>.from(j['ownedItems'] ?? []),
  );
  Map<String,dynamic> toJson()=>{'id':id,'nickname':nickname,'xp':xp,'coins':coins,'streak':streak,'lastProofDate': lastProofDate?.toIso8601String(),'ownedItems':ownedItems};
  int get level => (xp~/100)+1;
}

class Challenge {
  String id;
  String title;
  String description;
  String category;
  int durationDays;
  String creatorId;
  List<String> participants;
  DateTime createdAt;
  Challenge({required this.id, required this.title, required this.description, required this.category, required this.durationDays, required this.creatorId, List<String>? participants, DateTime? createdAt})
    : participants = participants ?? [], createdAt = createdAt ?? DateTime.now();
  factory Challenge.fromJson(Map<String,dynamic> j) => Challenge(
    id: j['id'], title: j['title'], description: j['description'], category: j['category'], durationDays: j['durationDays'], creatorId: j['creatorId'],
    participants: List<String>.from(j['participants'] ?? []),
    createdAt: j['createdAt']!=null? DateTime.parse(j['createdAt']): DateTime.now()
  );
  Map<String,dynamic> toJson()=>{'id':id,'title':title,'description':description,'category':category,'durationDays':durationDays,'creatorId':creatorId,'participants':participants,'createdAt':createdAt.toIso8601String()};
}

class Proof {
  String id;
  String userId;
  String challengeId;
  String? note;
  String? imagePath;
  DateTime timestamp;
  Proof({required this.id, required this.userId, required this.challengeId, this.note, this.imagePath, required this.timestamp});
  factory Proof.fromJson(Map<String,dynamic> j) => Proof(id: j['id'], userId: j['userId'], challengeId: j['challengeId'], note: j['note'], imagePath: j['imagePath'], timestamp: DateTime.parse(j['timestamp']));
  Map<String,dynamic> toJson()=>{'id':id,'userId':userId,'challengeId':challengeId,'note':note,'imagePath':imagePath,'timestamp':timestamp.toIso8601String()};
}

/* UI App */
class ChallengeClubApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Challenge Club',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: Color(0xFF0E0E0E), colorScheme: ColorScheme.dark(primary: Color(0xFF7F5DFF))),
      home: RootScreen(),
    );
  }
}

class RootScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    if (storage.currentUser == null) return SignInPage();
    return MainTabs();
  }
}

/* SignIn */
class SignInPage extends StatefulWidget { @override State<SignInPage> createState()=> _SignInPageState(); }
class _SignInPageState extends State<SignInPage> {
  final ctrl = TextEditingController();
  @override
  Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context, listen:false);
    return Scaffold(
      body: SafeArea(child: Padding(padding: EdgeInsets.all(20), child: Column(children:[
        SizedBox(height:40),
        Text('Challenge Club', style: TextStyle(fontSize:32,color: Color(0xFF7F5DFF), fontWeight: FontWeight.bold)),
        SizedBox(height:12),
        TextField(controller: ctrl, decoration: InputDecoration(labelText: 'Nickname')),
        SizedBox(height:12),
        ElevatedButton(onPressed: ()=> storage.createUser(ctrl.text.trim()), child: Text('Start')),
        SizedBox(height:8),
        Text('Local offline MVP demo'),
      ],),),),
    );
  }
}

/* Tabs */
class MainTabs extends StatefulWidget { @override State<MainTabs> createState()=> _MainTabsState(); }
class _MainTabsState extends State<MainTabs> {
  int idx=0;
  final pages = [HomePage(), ChallengesListPage(), CreateChallengePage(), ShopPage(), ProfilePage()];
  @override Widget build(BuildContext context) {
    return Scaffold(
      body: pages[idx],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: idx,
        onTap: (i)=> setState(()=> idx=i),
        backgroundColor: Color(0xFF0E0E0E),
        selectedItemColor: Color(0xFF00D27F),
        unselectedItemColor: Colors.white70,
        items: [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.flag), label: 'Challenges'),
          BottomNavigationBarItem(icon: Icon(Icons.add), label: 'Create'),
          BottomNavigationBarItem(icon: Icon(Icons.store), label: 'Shop'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

/* HomePage */
class HomePage extends StatelessWidget {
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    final user = storage.currentUser!;
    return SafeArea(child: Padding(padding: EdgeInsets.all(12), child: Column(children:[
      Row(children:[
        CircleAvatar(radius:24, child: Text(user.nickname.substring(0,1).toUpperCase())),
        SizedBox(width:12),
        Expanded(child: Text('Salom, ${user.nickname}', style: TextStyle(fontSize:18, fontWeight: FontWeight.bold))),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children:[
          Text('Lvl ${user.level}', style: TextStyle(color: Color(0xFF7F5DFF), fontWeight: FontWeight.bold)),
          SizedBox(height:6),
          Text('${user.xp} XP • ${user.coins} C', style: TextStyle(color: Colors.white70)),
        ])
      ]),
      SizedBox(height:14),
      Expanded(child: storage.challenges.isEmpty ? Center(child: Text('Hech qanday challenge yoq')) :
        ListView.builder(itemCount: storage.challenges.length, itemBuilder: (context,i){
          final ch = storage.challenges[i];
          final joined = ch.participants.contains(user.id);
          final myProofs = storage.proofs[ch.id]?.where((p)=>p.userId==user.id).length ?? 0;
          return Card(color: Color(0xFF121212), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), child: ListTile(
            title: Text(ch.title, style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${ch.category} • ${ch.durationDays} kun • ${ch.participants.length} ishtirokchi\n${myProofs} kun bajargan'),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children:[
              if (!joined) ElevatedButton(onPressed: ()=> storage.joinChallenge(ch.id), child: Text('Qo\'shilish')),
              if (joined) ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF00D27F)), onPressed: ()=> Navigator.push(context, MaterialPageRoute(builder: (_)=> ProofSubmitPage(challenge: ch))), child: Text('Isbot')),
            ]),
          ));
        }))
    ],),));
  }
}

/* Challenges list page */
class ChallengesListPage extends StatelessWidget {
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    return Scaffold(appBar: AppBar(title: Text('Challenges'), backgroundColor: Color(0xFF0E0E0E)), body: ListView(padding: EdgeInsets.all(16), children: storage.challenges.map((c)=> ListTile(title: Text(c.title), subtitle: Text(c.description), trailing: ElevatedButton(onPressed: ()=> Navigator.push(context, MaterialPageRoute(builder: (_)=> ProofSubmitPage(challenge: c))), child: Text('Open')))).toList()));
  }
}

/* Create challenge */
class CreateChallengePage extends StatefulWidget { @override State<CreateChallengePage> createState()=> _CreateChallengePageState(); }
class _CreateChallengePageState extends State<CreateChallengePage> {
  final t1 = TextEditingController();
  final t2 = TextEditingController();
  String cat = 'Health'; int dur = 7;
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context, listen:false);
    return Scaffold(appBar: AppBar(title: Text('Create Challenge'), backgroundColor: Color(0xFF0E0E0E)), body: Padding(padding: EdgeInsets.all(16), child: Column(children:[
      TextField(controller: t1, decoration: InputDecoration(labelText: 'Name')),
      SizedBox(height:10),
      TextField(controller: t2, decoration: InputDecoration(labelText: 'Short description')),
      SizedBox(height:10),
      Row(children:[ DropdownButton<String>(value: cat, items: ['Health','Study','Fitness','Detox','Ibadat'].map((e)=> DropdownMenuItem(child: Text(e), value: e)).toList(), onChanged: (v)=> setState(()=> cat=v!)), Spacer(), DropdownButton<int>(value: dur, items: [3,7,14,21,30].map((e)=> DropdownMenuItem(child: Text('$e'), value: e)).toList(), onChanged: (v)=> setState(()=> dur=v!)), ]),
      SizedBox(height:12),
      ElevatedButton(onPressed: (){
        if (t1.text.trim().isEmpty) return;
        storage.createChallenge(t1.text.trim(), t2.text.trim(), cat, dur);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Challenge created')));
        t1.clear(); t2.clear();
      }, child: Text('Create'))
    ],),));
  }
}

/* Proof submit */
class ProofSubmitPage extends StatefulWidget {
  final Challenge challenge;
  ProofSubmitPage({required this.challenge});
  @override State<ProofSubmitPage> createState()=> _ProofSubmitPageState();
}
class _ProofSubmitPageState extends State<ProofSubmitPage> {
  final note = TextEditingController();
  XFile? picked;
  final picker = ImagePicker();
  bool uploading = false;
  Future<void> pick() async {
    final f = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f==null) return;
    setState(()=> picked = f);
  }
  Future<void> submit() async {
    final storage = Provider.of<AppStorage>(context, listen:false);
    setState(()=> uploading = true);
    await storage.submitProof(widget.challenge.id, note: note.text.trim(), image: picked);
    setState(()=> uploading = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Proof submitted')));
    Navigator.pop(context);
  }
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    final my = storage.proofs[widget.challenge.id]?.where((p)=>p.userId==storage.currentUser!.id).toList() ?? [];
    return Scaffold(appBar: AppBar(title: Text(widget.challenge.title)), body: Padding(padding: EdgeInsets.all(16), child: Column(children:[
      Text(widget.challenge.description),
      SizedBox(height:8),
      TextField(controller: note, decoration: InputDecoration(labelText: 'Note')),
      SizedBox(height:8),
      Row(children:[ ElevatedButton.icon(onPressed: pick, icon: Icon(Icons.photo), label: Text('Pick')), SizedBox(width:12), ElevatedButton(onPressed: uploading?null: submit, child: Text(uploading?'Uploading...':'Submit')) ]),
      SizedBox(height:12),
      Text('Your proofs:'),
      Expanded(child: ListView.builder(itemCount: my.length, itemBuilder: (context,i){
        final p = my[i];
        return ListTile(leading: p.imagePath!=null? Image.file(File(p.imagePath!), width:40,height:40,fit:BoxFit.cover) : Icon(Icons.check_circle, color: Color(0xFF00D27F)), title: Text(p.note ?? 'Proof ${i+1}'), subtitle: Text(p.timestamp.toLocal().toString()));
      }))
    ],),));
  }
}

/* Shop */
class ShopPage extends StatelessWidget {
  final items = [{'id':'skin_neon','name':'Neon Skin','price':300},{'id':'badge_star','name':'Star Badge','price':120},{'id':'boost_x2','name':'XP x2 (24h)','price':200},{'id':'premium_month','name':'Premium (1 month)','price':999}];
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    return Scaffold(appBar: AppBar(title: Text('Shop'), backgroundColor: Color(0xFF0E0E0E)), body: ListView(padding: EdgeInsets.all(16), children: [
      ...items.map((it)=> Card(color: Color(0xFF121212), margin: EdgeInsets.only(bottom:12), child: ListTile(title: Text(it['name']!), subtitle: Text('${it['price']} Coins'), trailing: ElevatedButton(onPressed: (){
        final ok = storage.buyItem(it['id']!, it['price'] as int);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok?'Purchased':'Not enough coins')));
      }, child: Text('Buy'))))),
      SizedBox(height:20),
      ElevatedButton(onPressed: (){
        final reward = 10 + (Provider.of<AppStorage>(context, listen:false).currentUser!.streak * 2);
        final s = Provider.of<AppStorage>(context, listen:false);
        s.currentUser!.coins += reward;
        s.updateUser(s.currentUser!);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Daily box: +$reward coins')));
      }, child: Text('Claim Daily Box'))
    ],));
  }
}

/* Profile */
class ProfilePage extends StatelessWidget {
  @override Widget build(BuildContext context) {
    final storage = Provider.of<AppStorage>(context);
    final user = storage.currentUser!;
    return Scaffold(appBar: AppBar(title: Text('Profile'), backgroundColor: Color(0xFF0E0E0E)), body: Padding(padding: EdgeInsets.all(16), child: Column(children:[
      CircleAvatar(radius:44, backgroundColor: Color(0xFF7F5DFF), child: Text(user.nickname.substring(0,1).toUpperCase(), style: TextStyle(fontSize:28))),
      SizedBox(height:12),
      Text(user.nickname, style: TextStyle(fontSize:20)),
      SizedBox(height:6),
      LinearProgressIndicator(value: (user.xp % 100)/100, color: Color(0xFF00D27F), backgroundColor: Colors.white10),
      SizedBox(height:6),
      Text('${user.xp} XP • Level ${user.level} • ${user.streak} day streak', style: TextStyle(color: Colors.white70)),
      SizedBox(height:12),
      ElevatedButton(onPressed: ()=> Provider.of<AppStorage>(context, listen:false).signOut(), child: Text('Sign out')),
      SizedBox(height:12),
      Text('Joined/Created:'),
      Expanded(child: ListView(children: storage.challenges.where((c)=> c.creatorId==user.id || c.participants.contains(user.id)).map((c)=> ListTile(title: Text(c.title), subtitle: Text('${c.participants.length} participants'))).toList()))
    ],)));
  }
}