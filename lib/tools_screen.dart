import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'nav.dart';
import 'ai.dart';
import 'store.dart';
import 'supabase_service.dart';
import 'widgets.dart';
import 'theme.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});
  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final _speech = stt.SpeechToText();
  final _picker = ImagePicker();
  final List<_KitchenTimer> _timers = [];
  XFile? _fridgePhoto;
  bool _listening = false;
  bool _busy = false;
  List<Map<String, dynamic>> nutrition = Store.nutrition;
  List<Map<String, dynamic>> expenses = Store.expenses;
  List<String> collections = Store.collections;

  @override
  void dispose() {
    for (final t in _timers) { t.timer?.cancel(); }
    _speech.stop();
    super.dispose();
  }

  double _sum(String key) { final today=DateTime.now().toIso8601String().substring(0,10); return nutrition.where((e)=>(e['date']??'').toString().startsWith(today)).fold<double>(0,(v,e)=>v+((e[key] as num?)?.toDouble()??0)); }

  Future<void> _addNutrition() async {
    final title = TextEditingController();
    final kcal = TextEditingController();
    final protein = TextEditingController();
    final fat = TextEditingController();
    final carbs = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Добавить приём пищи'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Блюдо')),
        TextField(controller: kcal, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Ккал')),
        Row(children: [Expanded(child: TextField(controller: protein, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Белки, г'))), const SizedBox(width: 8), Expanded(child: TextField(controller: fat, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Жиры, г')))]),
        TextField(controller: carbs, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Углеводы, г')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c,false), child: const Text('Отмена')), FilledButton(onPressed: () => Navigator.pop(c,true), child: const Text('Сохранить'))],
    ));
    if (ok == true && title.text.trim().isNotEmpty) {
      final row = {'title':title.text.trim(),'kcal':double.tryParse(kcal.text)??0,'protein':double.tryParse(protein.text)??0,'fat':double.tryParse(fat.text)??0,'carbs':double.tryParse(carbs.text)??0,'date':DateTime.now().toIso8601String()};
      setState(() { nutrition = [...nutrition,row]; Store.saveNutrition(nutrition); });
      if (SupabaseService.user != null) { try { await SupabaseService.syncNutrition({'title':row['title'],'kcal':row['kcal'],'protein':row['protein'],'fat':row['fat'],'carbs':row['carbs']}); } catch (_) {} }
    }
    title.dispose(); kcal.dispose(); protein.dispose(); fat.dispose(); carbs.dispose();
  }

  Future<void> _addExpense() async {
    final title = TextEditingController(); final amount = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Новый расход'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller:title, decoration:const InputDecoration(labelText:'Покупка')), TextField(controller:amount, keyboardType:const TextInputType.numberWithOptions(decimal:true), decoration:const InputDecoration(labelText:'Сумма, ₽'))]),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))],
    ));
    final n=double.tryParse(amount.text.replaceAll(',','.'));
    if(ok==true && title.text.trim().isNotEmpty && n!=null && n>=0){
      final row={'title':title.text.trim(),'amount':n,'date':DateTime.now().toIso8601String()};
      setState((){expenses=[...expenses,row];Store.saveExpenses(expenses);});
      if(SupabaseService.user!=null){try{await SupabaseService.addExpense(title:row['title'] as String,amount:n,category:'Продукты',date:row['date'] as String);}catch(_){}}
    }
    title.dispose();amount.dispose();
  }

  Future<void> _substitute() async {
    final ingredient=TextEditingController(); final dish=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Чем заменить ингредиент?'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:ingredient,decoration:const InputDecoration(labelText:'Ингредиент')),TextField(controller:dish,decoration:const InputDecoration(labelText:'Блюдо (необязательно'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Найти замены'))]));
    if(ok==true&&ingredient.text.trim().isNotEmpty){setState(()=>_busy=true);try{final options=await Ai.substitutions(ingredient.text.trim(),context:dish.text.trim());if(mounted)showDialog(context:context,builder:(c)=>AlertDialog(title:const Text('Варианты замены'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[for(final x in options)Padding(padding:const EdgeInsets.only(bottom:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${x['name']} · ${x['ratio']}',style:const TextStyle(fontWeight:FontWeight.w800)),Text('${x['note']}')]))])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))]));}catch(e){if(mounted)snack(context,'Не удалось подобрать замену: $e');}if(mounted)setState(()=>_busy=false);}
    ingredient.dispose();dish.dispose();
  }

  Future<void> _addCollection() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(context:context,builder:(x)=>AlertDialog(title:const Text('Новая коллекция'),content:TextField(controller:c,decoration:const InputDecoration(hintText:'Например, Завтраки')),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('Создать'))]));
    if(ok==true&&c.text.trim().isNotEmpty){setState((){collections=[...collections,c.text.trim()];Store.saveCollections(collections);});}
    c.dispose();
  }

  Future<void> _addTimer() async {
    final label=TextEditingController(text:'Таймер кухни'); final mins=TextEditingController(text:'5');
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Новый таймер'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:label,decoration:const InputDecoration(labelText:'Название')),TextField(controller:mins,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Минуты'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Запустить'))]));
    final m=int.tryParse(mins.text);
    if(ok==true&&m!=null&&m>0&&m<=240){final t=_KitchenTimer(label.text.trim().isEmpty?'Таймер':label.text.trim(),m*60);t.timer=Timer.periodic(const Duration(seconds:1),(timer){if(!mounted)return;setState((){if(t.left>0)t.left--;if(t.left==0){timer.cancel();t.done=true;}});});setState(()=>_timers.add(t));}
    label.dispose();mins.dispose();
  }

  Future<void> _voice() async {
    if(_listening){await _speech.stop();setState(()=>_listening=false);return;}
    final available=await _speech.initialize(onStatus:(s){if(s=='done'&&mounted)setState(()=>_listening=false);},onError:(_){if(mounted)setState(()=>_listening=false);});
    if(!available){if(mounted)snack(context,'Распознавание речи недоступно. Проверь разрешение микрофона.');return;}
    setState(()=>_listening=true);
    await _speech.listen(localeId:'ru_RU',listenFor:const Duration(seconds:12),onResult:(r){if(r.finalResult){_runVoiceCommand(r.recognizedWords);}});
  }

  void _runVoiceCommand(String raw){
    final q=raw.toLowerCase().trim();
    if(q.startsWith('добавь ')){
      final name=raw.substring(7).trim();
      if(name.isNotEmpty){final p=Store.loadProducts()..add(Product(name));Store.saveProducts(p);snack(context,'Добавлено в холодильник: $name');}
    }else if(q.contains('открой рецепт')){NavBus.tab.value=NavBus.recipes;}
    else if(q.contains('открой холодильник')){NavBus.tab.value=NavBus.fridge;}
    else if(q.contains('открой покупки')){NavBus.tab.value=NavBus.shopping;}
    else if(q.contains('открой рацион')){NavBus.tab.value=NavBus.plan;}
    else{snack(context,'Команда не распознана. Скажи «добавь молоко» или «открой рецепты».');}
    if(mounted)setState(()=>_listening=false);
  }

  Future<void> _pickFridgePhoto() async {
    final x=await _picker.pickImage(source:ImageSource.camera,imageQuality:80,maxWidth:1600);
    if(x!=null&&mounted){setState(()=>_fridgePhoto=x);snack(context,'Фото сохранено в текущем сеансе. Для автоматического распознавания нужен vision API.');}
  }

  Future<void> _authDialog() async {
    final email=TextEditingController();final pass=TextEditingController();final name=TextEditingController();bool register=false;
    await showDialog(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:Text(register?'Создать аккаунт':'Войти в FridgeChef'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[if(register)TextField(controller:name,decoration:const InputDecoration(labelText:'Имя')),TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email')),TextField(controller:pass,obscureText:true,decoration:const InputDecoration(labelText:'Пароль'))])),actions:[TextButton(onPressed:()=>setD(()=>register=!register),child:Text(register?'Уже есть аккаунт':'Регистрация')),FilledButton(onPressed:()async{try{if(register){await SupabaseService.signUp(email.text,pass.text,name.text); }else{await SupabaseService.signIn(email.text,pass.text);}if(c.mounted)Navigator.pop(c);if(mounted)snack(context,'Аккаунт подключён');}catch(e){if(mounted)snack(context,'Ошибка входа: $e');}},child:Text(register?'Зарегистрироваться':'Войти'))])));
    email.dispose();pass.dispose();name.dispose();if(mounted)setState((){});
  }

  Future<void> _sync() async {
    setState(()=>_busy=true);
    try{final n=await SupabaseService.syncAll();if(mounted)snack(context,'Синхронизировано записей: $n');}
    catch(e){if(mounted)snack(context,'Синхронизация не выполнена: $e');}
    if(mounted)setState(()=>_busy=false);
  }

  Future<void> _family() async {
    final c=TextEditingController();bool join=false;
    await showDialog(context:context,builder:(x)=>StatefulBuilder(builder:(x,setD)=>AlertDialog(title:Text(join?'Вступить в семью':'Создать семейную группу'),content:TextField(controller:c,decoration:InputDecoration(labelText:join?'Код приглашения':'Название семьи')),actions:[TextButton(onPressed:()=>setD(()=>join=!join),child:Text(join?'Создать группу':'Есть код? Вступить')),FilledButton(onPressed:()async{try{if(join){await SupabaseService.joinFamily(c.text);if(mounted)snack(context,'Вы вступили в группу');}else{final code=await SupabaseService.createFamily(c.text.trim().isEmpty?'Моя семья':c.text.trim());if(mounted)snack(context,'Код приглашения: $code');}if(x.mounted)Navigator.pop(x);}catch(e){if(mounted)snack(context,'Ошибка: $e');}},child:const Text('Продолжить'))])));
    c.dispose();
  }

  Widget _section(String title,String subtitle,IconData icon,List<Widget> children){return AppCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Icon(icon),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:17)),Text(subtitle,style:Theme.of(context).textTheme.bodySmall)]))]),const SizedBox(height:12),...children]));}

  @override
  Widget build(BuildContext context){
    final user=SupabaseService.user;
    final total=expenses.fold<double>(0,(v,e)=>v+((e['amount'] as num?)?.toDouble()??0));
    return Scaffold(appBar:AppBar(title:const Text('Инструменты',style:TextStyle(fontWeight:FontWeight.w800))),body:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,32),children:[
      _section('Облачный аккаунт',user?.email??'Офлайн-режим · данные хранятся на устройстве',Icons.cloud_sync,[
        if(user==null)FilledButton.icon(onPressed:SupabaseService.ready?_authDialog:null,icon:const Icon(Icons.login),label:const Text('Войти или зарегистрироваться'))
        else ...[Text('Подключён: ${user.email??user.id}'),Wrap(spacing:8,children:[FilledButton.icon(onPressed:_busy?null:_sync,icon:_busy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.sync),label:const Text('Синхронизировать данные')),TextButton(onPressed:_family,child:const Text('Семья')),TextButton(onPressed:()async{await SupabaseService.signOut();if(mounted)setState((){});},child:const Text('Выйти'))])]
      ]),
      _section('Питание за сегодня','Калории и БЖУ · данные можно добавлять вручную',Icons.monitor_heart,[
        Wrap(spacing:8,runSpacing:8,children:[_metric('Ккал',_sum('kcal').round()),_metric('Белки',_sum('protein').round()),_metric('Жиры',_sum('fat').round()),_metric('Углеводы',_sum('carbs').round())]),
        const SizedBox(height:8),OutlinedButton.icon(onPressed:_addNutrition,icon:const Icon(Icons.add),label:const Text('Добавить приём пищи')),
        for(final e in nutrition.reversed.take(3))ListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text('${e['title']}'),subtitle:Text('${e['kcal']} ккал · Б ${e['protein']} г · Ж ${e['fat']} г · У ${e['carbs']} г'))
      ]),
      _section('Кухонный бюджет','Учитывай расходы на продукты',Icons.account_balance_wallet,[
        Text('Всего записано: ${total.toStringAsFixed(2)} ₽',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:18)),OutlinedButton.icon(onPressed:_addExpense,icon:const Icon(Icons.add),label:const Text('Добавить расход')),
        for(final e in expenses.reversed.take(3))ListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text('${e['title']}'),trailing:Text('${(e['amount'] as num).toStringAsFixed(2)} ₽'))
      ]),
      _section('Коллекции рецептов','Создавай тематические папки',Icons.bookmarks,[
        OutlinedButton.icon(onPressed:_addCollection,icon:const Icon(Icons.create_new_folder_outlined),label:const Text('Создать коллекцию')),
        if(collections.isEmpty)const Text('Пока нет коллекций') else Wrap(spacing:8,runSpacing:8,children:[for(final c in collections)Chip(label:Text(c),onDeleted:(){setState(()=>collections.remove(c));Store.saveCollections(collections);})])
      ]),
      _section('Кухонные таймеры','Несколько таймеров одновременно',Icons.timer,[
        OutlinedButton.icon(onPressed:_addTimer,icon:const Icon(Icons.add_alarm),label:const Text('Добавить таймер')),
        if(_timers.isEmpty)const Text('Таймеры ещё не запущены'),
        for(final t in _timers)ListTile(contentPadding:EdgeInsets.zero,title:Text(t.name),subtitle:Text(t.done?'Готово!': '${t.left~/60}:${(t.left%60).toString().padLeft(2,'0')}'),trailing:IconButton(icon:const Icon(Icons.close),onPressed:(){t.timer?.cancel();setState(()=>_timers.remove(t));}))
      ]),
      _section('Голосовое управление','Скажи «добавь молоко», «открой покупки» или «открой рецепты»',Icons.mic,[
        FilledButton.icon(onPressed:_voice,icon:Icon(_listening?Icons.stop:Icons.mic),label:Text(_listening?'Остановить':'Говорить'))
      ]),
      _section('Замена ингредиентов','ИИ подберёт варианты с пропорциями и пояснениями',Icons.swap_horiz,[OutlinedButton.icon(onPressed:_busy?null:_substitute,icon:const Icon(Icons.auto_awesome),label:const Text('Подобрать замену'))]),
      _section('Фото холодильника','Съёмка доступна; автоматическое распознавание подключается через vision-модель',Icons.photo_camera,[
        OutlinedButton.icon(onPressed:_pickFridgePhoto,icon:const Icon(Icons.camera_alt),label:const Text('Сфотографировать холодильник')),
        if(_fridgePhoto!=null)ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.file(File(_fridgePhoto!.path),height:170,fit:BoxFit.cover))
      ]),
    ]));
  }

  Widget _metric(String label,int value)=>Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Text('$label\n$value',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w700)));
}

class _KitchenTimer{final String name;int left;bool done=false;Timer? timer;_KitchenTimer(this.name,this.left);}
