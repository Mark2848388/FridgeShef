import 'package:supabase_flutter/supabase_flutter.dart';
import 'store.dart';

/// Supabase client uses only the public publishable key. RLS protects user rows.
class SupabaseService {
  static const projectUrl = 'https://gbkdvhgavxktuokavmyk.supabase.co';
  static const publishableKey = 'sb_publishable_p_ArDa_GPJEe2cbBBJvqJw_BQ37Oyy0';
  static bool ready = false;
  static SupabaseClient? get client => ready ? Supabase.instance.client : null;
  static User? get user => client?.auth.currentUser;

  static Future<void> init() async {
    try {
      await Supabase.initialize(url: projectUrl, publishableKey: publishableKey);
      ready = true;
    } catch (_) {
      // Keep offline mode available if initialization is unavailable.
      ready = false;
    }
  }

  static Future<void> signUp(String email, String password, String displayName) async {
    final c = client;
    if (c == null) throw Exception('Supabase не инициализирован');
    final res = await c.auth.signUp(email: email.trim(), password: password);
    final u = res.user;
    if (u == null || res.session == null) {
      throw Exception('Регистрация создана. Подтверди email по письму, затем войди.');
    }
    try { await c.from('profiles').upsert({'id': u.id, 'display_name': displayName.trim()}); } catch (_) {}
  }

  static Future<void> signIn(String email, String password) async {
    final c = client;
    if (c == null) throw Exception('Supabase не инициализирован');
    await c.auth.signInWithPassword(email: email.trim(), password: password);
  }

  static Future<void> signOut() async { await client?.auth.signOut(); }

  static String _mergeKey(Product p) {
    final barcode = (p.barcode ?? '').trim();
    return barcode.isNotEmpty ? 'barcode:$barcode' : 'name:${p.name.trim().toLowerCase()}';
  }
  static String _key(Product p, int i) {
    final barcode = (p.barcode ?? '').trim();
    if (barcode.isNotEmpty) return 'barcode:$barcode';
    return 'name:${p.name.trim().toLowerCase()}:${p.purchasedAt?.millisecondsSinceEpoch ?? i}';
  }

  /// Upload local fridge snapshot. Local data remains available offline.
  static Future<int> syncFridge() async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');
    final products = Store.loadProducts();
    final remote = await c.from('fridge_items').select('product_data').eq('user_id',u.id);
    final known = products.map(_mergeKey).toSet();
    for (final row in remote as List) {
      final data = row['product_data'];
      if (data is Map) {
        try { final p = Product.fromJson(Map<String,dynamic>.from(data)); final k = _mergeKey(p); if (!known.contains(k)) { products.add(p); known.add(k); } } catch (_) {}
      }
    }
    Store.saveProducts(products);
    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < products.length; i++) {
      final p = products[i];
      rows.add({
        'user_id': u.id,
        'client_key': _key(p, i),
        'name': p.name,
        'quantity': p.qty,
        'barcode': p.barcode,
        'expires_at': p.expires?.toIso8601String().split('T').first,
        'product_data': p.toJson(),
        'updated_at': DateTime.now().toIso8601String(),
      });
    }
    if (rows.isNotEmpty) {
      await c.from('fridge_items').upsert(rows, onConflict: 'user_id,client_key');
    }
    return rows.length;
  }

  static Future<int> syncAll() async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');
    final count = await syncFridge();
    // Keep one cloud list per account or family and merge its items by stable key.
    final membership = await c.from('family_members').select('group_id').eq('user_id',u.id).limit(1);
    final familyId = (membership as List).isEmpty ? null : membership.first['group_id'];
    final existing = familyId == null
      ? await c.from('shopping_lists').select('id').eq('user_id',u.id).isFilter('family_group_id',null).order('created_at').limit(1)
      : await c.from('shopping_lists').select('id').eq('family_group_id',familyId).order('created_at').limit(1);
    String listId;
    if ((existing as List).isEmpty) {
      final created = await c.from('shopping_lists').insert({'user_id':u.id,'title':familyId==null?'Мои покупки':'Семейные покупки','family_group_id':familyId}).select('id').single();
      listId = created['id'].toString();
    } else { listId = existing.first['id'].toString(); }
    final shopping = Store.shopping;
    final remoteItems = await c.from('shopping_list_items').select('client_key,item_name,unit,is_done').eq('list_id',listId);
    final mergedItems = <String,Map<String,dynamic>>{};
    for (final remoteItem in remoteItems as List) {
      final itemName = (remoteItem['item_name'] ?? 'Продукт').toString();
      final key = (remoteItem['client_key'] ?? 'name:${itemName.toLowerCase()}').toString();
      mergedItems[key] = {'item':itemName,'qty':(remoteItem['unit'] ?? '').toString(),'done':remoteItem['is_done']==true};
    }
    for (final localItem in shopping) {
      final barcode = (localItem['barcode'] ?? '').toString();
      final itemName = (localItem['item'] ?? localItem['name'] ?? 'Продукт').toString();
      final key = barcode.isNotEmpty ? 'barcode:$barcode' : 'name:${itemName.trim().toLowerCase()}';
      mergedItems[key] = {...localItem,'item':itemName};
    }
    Store.saveShopping(mergedItems.values.toList());
    final shoppingRows = <String,Map<String,dynamic>>{};
    for (final e in mergedItems.entries) {
      final item = e.value;
      final itemName = (item['item'] ?? item['name'] ?? 'Продукт').toString();
      final key = e.key;
      shoppingRows[key] = {
        'list_id':listId, 'client_key':key, 'item_name':itemName,
        'quantity':null, 'unit':(item['qty'] ?? '').toString(), 'is_done':item['done']==true,
      };
    }
    if (shoppingRows.isNotEmpty) {
      await c.from('shopping_list_items').upsert(shoppingRows.values.toList(), onConflict:'list_id,client_key');
    }
    final plan = Store.plan;
    if (plan != null) {
      await c.from('meal_plans').upsert({'user_id':u.id,'title':'План питания','starts_on':DateTime.now().toIso8601String().split('T').first,'days':plan['days'] ?? 7,'plan_data':plan}, onConflict:'user_id,title,starts_on');
    }
    for (final e in Store.nutrition) {
      final date = (e['date'] ?? DateTime.now().toIso8601String()).toString();
      await c.from('nutrition_entries').upsert({
        'user_id':u.id, 'client_key':'$date:${e['title']}',
        'entry_date':date.substring(0,10), 'title':e['title'],
        'kcal':e['kcal'] ?? 0, 'protein':e['protein'] ?? 0,
        'fat':e['fat'] ?? 0, 'carbs':e['carbs'] ?? 0,
      }, onConflict:'user_id,client_key');
    }
    for (final e in Store.expenses) {
      final date = (e['date'] ?? DateTime.now().toIso8601String()).toString();
      await c.from('kitchen_expenses').upsert({
        'user_id':u.id, 'client_key':'$date:${e['title']}:${e['amount']}',
        'title':e['title'], 'amount':e['amount'] ?? 0,
        'category':'Продукты', 'spent_on':date.substring(0,10),
      }, onConflict:'user_id,client_key');
    }
    final cols = Store.collections;
    if (cols.isNotEmpty) {
      for (final title in cols) {
        await c.from('recipe_collections').upsert({'user_id':u.id,'title':title}, onConflict:'user_id,title');
      }
    }
    return count + mergedItems.length;
  }

  static Future<int> syncNutrition(Map<String, dynamic> row) async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');
    final date = (row['date'] ?? DateTime.now().toIso8601String()).toString();
    await c.from('nutrition_entries').upsert({
      'user_id':u.id, 'client_key':'$date:${row['title']}',
      'entry_date':date.substring(0,10), 'title':row['title'],
      'kcal':row['kcal'] ?? 0, 'protein':row['protein'] ?? 0,
      'fat':row['fat'] ?? 0, 'carbs':row['carbs'] ?? 0,
    }, onConflict:'user_id,client_key');
    return 1;
  }

  static Future<int> addExpense({required String title, required num amount, required String category, required String date}) async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');
    await c.from('kitchen_expenses').upsert({'user_id':u.id,'client_key':'$date:$title:$amount','title':title,'amount':amount,'category':category,'spent_on':date.substring(0,10)}, onConflict:'user_id,client_key');
    return 1;
  }

  static Future<String> createFamily(String name) async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');

    // One family per user for simplicity: if already a member, return existing invite code.
    final existing = await currentFamily();
    if (existing != null) {
      return existing['invite_code']?.toString() ?? '';
    }

    final row = await c
        .from('family_groups')
        .insert({'name': name, 'owner_id': u.id})
        .select('id,invite_code,name')
        .single();
    try {
      await c.from('family_members').insert({
        'group_id': row['id'],
        'user_id': u.id,
        'role': 'owner',
      });
    } catch (_) {
      // Group was created; membership insert can fail under strict RLS race.
      // Owner can still read the group via owner_id policy.
    }
    return row['invite_code'].toString();
  }

  static Future<void> joinFamily(String inviteCode) async {
    final c = client;
    final u = user;
    if (c == null || u == null) throw Exception('Сначала войди в аккаунт');
    final code = inviteCode.trim().toUpperCase();
    if (code.isEmpty) throw Exception('Введи код приглашения');
    await c.rpc('join_family_by_code', params: {'invite_code_input': code});
  }

  /// Current family group for the signed-in user (name + invite code), or null.
  static Future<Map<String, dynamic>?> currentFamily() async {
    final c = client;
    final u = user;
    if (c == null || u == null) return null;
    try {
      final membership = await c
          .from('family_members')
          .select('group_id,role')
          .eq('user_id', u.id)
          .limit(1);
      if ((membership as List).isEmpty) {
        // Fallback: groups owned by user but membership row missing.
        final owned = await c
            .from('family_groups')
            .select('id,name,invite_code')
            .eq('owner_id', u.id)
            .limit(1);
        if ((owned as List).isEmpty) return null;
        return Map<String, dynamic>.from(owned.first);
      }
      final groupId = membership.first['group_id'];
      final groups = await c
          .from('family_groups')
          .select('id,name,invite_code')
          .eq('id', groupId)
          .limit(1);
      if ((groups as List).isEmpty) return null;
      return Map<String, dynamic>.from(groups.first);
    } catch (_) {
      return null;
    }
  }
}
