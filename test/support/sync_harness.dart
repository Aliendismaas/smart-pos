import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/features/expenses/data/models/expense_model.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A phone: its own Hive folder. Only one phone is open at a time.
class TestPhone {
  final Directory dir;

  TestPhone._(this.dir);

  static Future<TestPhone> create(String name) async =>
      TestPhone._(await Directory.systemTemp.createTemp('sync_$name'));

  static bool _adapters = false;

  Future<void> open() async {
    await Hive.close();
    Hive.init(dir.path);
    if (!_adapters) {
      Hive.registerAdapter(ProductModelAdapter(), override: true);
      Hive.registerAdapter(ShopModelAdapter(), override: true);
      Hive.registerAdapter(SaleItemModelAdapter(), override: true);
      Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
      Hive.registerAdapter(ExpenseModelAdapter(), override: true);
      _adapters = true;
    }
    await Hive.openBox<ProductModel>(HiveDatabase.productBoxName);
    await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName);
    await Hive.openBox(HiveDatabase.settingsBoxName);
    await Hive.openBox<SaleTransactionModel>(HiveDatabase.salesBoxName);
    await Hive.openBox<ExpenseModel>(HiveDatabase.expensesBoxName);
    await Hive.openBox(HiveDatabase.syncQueueBoxName);
    await Hive.openBox(HiveDatabase.dayBookBoxName);
    await Hive.openBox(HiveDatabase.customersBoxName);
    await Hive.openBox(HiveDatabase.inventoryBoxName);
    await Hive.openBox(HiveDatabase.staffBoxName);
  }

  Future<void> destroy() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// The server's sync rules in memory (same as the Laravel SyncEngine):
/// versioned changes, stock moved only by stock_delta, operations applied
/// once, sales never changed after they are made.
class FakeSyncServer {
  final accounts = <String, Map<String, String>>{}; // email -> account
  final _data =
      <String, Map<String, Map<String, dynamic>>>{}; // tenant -> key -> row
  final _version = <String, int>{};
  final _ops = <String, Set<String>>{};
  final requests = <http.Request>[];
  final pushes = <List<Map<String, dynamic>>>[];

  /// Set to make the next requests fail like a dead network.
  bool offline = false;

  /// Ids of operations to reject as invalid.
  final rejectIds = <String>{};

  int pullLimit = 500;

  http.Client get client => MockClient(_handle);

  Map<String, Map<String, dynamic>> rows(String email) =>
      _data[accounts[email]!['tenant']] ?? {};

  Map<String, dynamic>? row(String email, String collection, String id) =>
      rows(email)['$collection:$id']?['data'] as Map<String, dynamic>?;

  Future<http.Response> _handle(http.Request request) async {
    if (offline) throw const SocketException('offline');
    requests.add(request);
    final path = request.url.path;
    http.Response json(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status);

    if (path == '/api/auth/google') {
      // Fake Google ID tokens: 'google|<id>|<email>|<name>'.
      final body = jsonDecode(request.body) as Map;
      final parts = '${body['id_token']}'.split('|');
      if (parts.length != 4 || parts[0] != 'google') {
        return json({'message': 'Google sign-in failed. Try again.'}, 422);
      }
      final email = parts[2].toLowerCase();
      var a = accounts[email];
      var created = false;
      if (a == null) {
        final business = '${body['business_name'] ?? ''}'.trim();
        if (business.isEmpty) {
          return json(
              {'needs_business_name': true, 'name': parts[3], 'email': email});
        }
        a = accounts[email] = {
          'tenant': 't${accounts.length + 1}',
          'name': parts[3],
          'business': business,
          'password': '',
        };
        created = true;
      }
      a['google'] = parts[1];
      return json({
        'token': 'token-${a['tenant']}',
        'user': {
          'name': a['name'],
          'email': email,
          'google': true,
          'has_password': a['password']!.isNotEmpty,
        },
        'tenant': {'business_name': a['business']},
      }, created ? 201 : 200);
    }

    if (path == '/api/register' || path == '/api/login') {
      final body = jsonDecode(request.body) as Map;
      final email = '${body['email']}'.toLowerCase();
      if (path == '/api/register') {
        if (accounts.containsKey(email)) {
          return json({
            'message': 'taken',
            'errors': {
              'email': [
                'An account with this email already exists. Sign in instead.'
              ],
            },
          }, 422);
        }
        accounts[email] = {
          'tenant': 't${accounts.length + 1}',
          'name': '${body['name']}',
          'business': '${body['business_name']}',
          'password': '${body['password']}',
        };
      } else {
        final a = accounts[email];
        if (a == null || a['password'] != body['password']) {
          return json({'message': 'Wrong email or password.'}, 422);
        }
      }
      final a = accounts[email]!;
      return json({
        'token': 'token-${a['tenant']}',
        'user': {'name': a['name'], 'email': email},
        'tenant': {'business_name': a['business']},
      }, path == '/api/register' ? 201 : 200);
    }

    final auth = request.headers['Authorization'] ?? '';
    final tenant = auth.startsWith('Bearer token-') ? auth.substring(13) : null;
    if (tenant == null || !accounts.values.any((a) => a['tenant'] == tenant)) {
      return json({'message': 'Unauthenticated.'}, 401);
    }
    final data = _data.putIfAbsent(tenant, () => {});

    if (path == '/api/logout') return json({'success': true});

    if (path == '/api/sync/push') {
      final ops = [
        for (final op
            in (jsonDecode(request.body) as Map)['operations'] as List)
          Map<String, dynamic>.from(op as Map),
      ];
      pushes.add(ops);
      final done = _ops.putIfAbsent(tenant, () => {});
      final synced = <String>[];
      final rejected = <Map<String, String>>[];
      for (final op in ops) {
        final id = '${op['id']}';
        if (rejectIds.contains(id)) {
          rejected.add({'id': id, 'message': 'bad'});
          continue;
        }
        if (done.add(id)) _apply(tenant, data, op);
        synced.add(id);
      }
      return json(
          {'success': true, 'synced_operations': synced, 'rejected': rejected});
    }

    if (path == '/api/sync/pull') {
      final since = int.parse(request.url.queryParameters['since'] ?? '0');
      final changes = data.values
          .where((r) => (r['version'] as int) > since)
          .toList()
        ..sort((a, b) => (a['version'] as int).compareTo(b['version'] as int));
      final page = changes.take(pullLimit).toList();
      return json({
        'cursor': page.isEmpty ? since : page.last['version'],
        'has_more': changes.length > pullLimit,
        'changes': [
          for (final r in page)
            {
              'collection': r['collection'],
              'id': r['id'],
              'version': r['version'],
              'deleted': r['data'] == null,
              'data': r['data'],
            },
        ],
      });
    }
    return json({'message': 'Not found'}, 404);
  }

  void _apply(String tenant, Map<String, Map<String, dynamic>> data,
      Map<String, dynamic> op) {
    final collection = '${op['table']}';
    final body = Map<String, dynamic>.from(op['data'] as Map);
    final id = '${body['id']}';
    final key = '$collection:$id';
    int next() => _version[tenant] = (_version[tenant] ?? 0) + 1;
    final existing = data[key];

    if (op['action'] == 'delete') {
      data[key] = {
        'collection': collection,
        'id': id,
        'version': next(),
        'data': null
      };
      return;
    }
    if (collection == 'sales' && existing != null) return;
    if (collection == 'products') {
      final delta = (body.remove('stock_delta') as num?)?.toInt() ?? 0;
      final old = existing?['data'] as Map?;
      if (old != null) {
        final stock = ((old['stock'] as num).toInt() + delta);
        body['stock'] = stock < 0 ? 0 : stock;
      }
    }
    data[key] = {
      'collection': collection,
      'id': id,
      'version': next(),
      'data': body
    };
  }
}
