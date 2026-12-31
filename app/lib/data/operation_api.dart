import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/format.dart';
import 'api.dart';

/// Operação da oficina: clientes, veículos, colaboradores, catálogo e OS.
class OperationApi {
  OperationApi(this._c);
  final SupabaseClient _c;
  static const pageSize = 50;

  static List<Json> _rows(dynamic v) => (v as List).cast<Json>();
  static String newId() => const Uuid().v4();

  /// Grava só se ninguém alterou o registro desde a leitura (coluna version).
  Future<Json> save(String table, String company, Json? current, Json fields) {
    if (current == null) {
      return _c.from(table).insert({'id': newId(), 'company_id': company, ...fields}).select().single();
    }
    return _c
        .from(table)
        .update(fields)
        .eq('id', current['id'] as String)
        .eq('version', current['version'] as int)
        .select()
        .single();
  }

  Future<void> remove(String table, String id) => _c.from(table).delete().eq('id', id).select('id').single();

  Future<Json> byId(String table, String id) => _c.from(table).select().eq('id', id).single();

  Future<List<Json>> _search(
    String table,
    String company,
    String search,
    int offset, {
    bool archived = false,
    String order = 'name',
    String columns = '*',
    Map<String, String> equals = const {},
  }) {
    var q = _c.from(table).select(columns).eq('company_id', company);
    q = archived ? q.not('archived_at', 'is', null) : q.isFilter('archived_at', null);
    for (final word in _words(search)) {
      q = q.like('search_text', '%$word%');
    }
    equals.forEach((k, v) => q = q.eq(k, v));
    return q.order(order, ascending: true).range(offset, offset + pageSize - 1);
  }

  /// Cada palavra precisa aparecer; curingas digitados viram espaço.
  static Iterable<String> _words(String s) {
    final only = digits(s);
    final numeric = RegExp(r'^[\d\s().\-/+]+$').hasMatch(s) && only.length >= 3;
    if (numeric) return [only];
    return fold(s).replaceAll(RegExp(r'[%_\\,]'), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  }

  // --- Clientes e veículos -------------------------------------------------
  Future<List<Json>> customers(String company, String search, {int offset = 0, bool archived = false}) =>
      _search('customers', company, search, offset, archived: archived);

  Future<List<Json>> vehiclesOf(String customer) =>
      _c.from('vehicles').select().eq('customer_id', customer).order('created_at', ascending: true);

  Future<List<Json>> vehicles(String company, String search) =>
      _search('vehicles', company, search.replaceAll('-', ''), 0, order: 'model', columns: '*, customers(id, name)');

  // --- Colaboradores -------------------------------------------------------
  Future<List<Json>> employees(String company) => _c
      .from('employees')
      .select()
      .eq('company_id', company)
      .order('is_active', ascending: false)
      .order('name', ascending: true);

  // --- Catálogo ------------------------------------------------------------
  Future<List<Json>> categories() => _c.from('item_categories').select().order('sort_order', ascending: true);

  Future<List<Json>> catalog(String company, String search, {int offset = 0, bool archived = false, String? kind}) =>
      _search('catalog_items', company, search, offset, archived: archived, equals: {'kind': ?kind});

  Future<List<Json>> masterItems(String search, {int offset = 0, String? kind}) {
    var q = _c.from('master_items').select();
    for (final word in _words(search)) {
      q = q.like('search_text', '%$word%');
    }
    if (kind != null) q = q.eq('kind', kind);
    return q.order('name', ascending: true).order('id', ascending: true).range(offset, offset + pageSize - 1);
  }

  Future<Set<String>> importedMasterIds(String company, List<String> ids) async => {
    for (final r
        in await _c
            .from('catalog_items')
            .select('master_item_id')
            .eq('company_id', company)
            .inFilter('master_item_id', ids))
      r['master_item_id'] as String,
  };

  Future<int> importMaster(String company, List<String> ids) =>
      _c.rpc<int>('import_master_items', params: {'p_company': company, 'p_items': ids});

  Future<List<Json>> similar(String name) async => _rows(await _c.rpc('find_similar_items', params: {'p_name': name}));

  Future<List<Json>> contributions(String company) => _c
      .from('catalog_contributions')
      .select()
      .eq('company_id', company)
      .order('created_at', ascending: false)
      .limit(100);

  Future<List<Json>> pendingContributions() => _c
      .from('catalog_contributions')
      .select('*, companies(trade_name)')
      .eq('status', 'pending')
      .order('created_at', ascending: true)
      .limit(50);

  Json _itemParams(Json f) => {
    'p_kind': f['kind'],
    'p_name': f['name'],
    'p_category': f['category_code'],
    'p_description': f['description'],
    'p_application': f['application'],
    'p_unit': f['unit'],
    'p_procedure': f['procedure'],
    'p_minutes': f['estimated_minutes'],
  };

  Future<void> submitContribution(String company, String? id, Json fields) =>
      _c.rpc<void>('submit_contribution', params: {'p_company': company, 'p_id': id, ..._itemParams(fields)});

  Future<void> review(String id, String decision, String note, String? master) => _c.rpc<void>(
    'platform_review_contribution',
    params: {'p_id': id, 'p_decision': decision, 'p_note': note, 'p_master': master},
  );

  Future<void> saveMaster(Json? current, Json fields, {String status = 'active'}) => _c.rpc<void>(
    'platform_save_master_item',
    params: {'p_id': current?['id'], 'p_version': current?['version'], 'p_status': status, ..._itemParams(fields)},
  );

  // --- Ordens de serviço ---------------------------------------------------
  Future<List<Json>> orders(
    String company, {
    List<String>? statuses,
    String search = '',
    String? customer,
    String? vehicle,
    int offset = 0,
  }) async => _rows(
    await _c.rpc(
      'list_service_orders',
      params: {
        'p_company': company,
        'p_statuses': statuses,
        'p_search': search,
        'p_customer': customer,
        'p_vehicle': vehicle,
        'p_limit': pageSize,
        'p_offset': offset,
      },
    ),
  );

  Future<Map<String, int>> orderCounts(String company) async => {
    for (final r in _rows(await _c.rpc('service_order_counts', params: {'p_company': company})))
      r['status'] as String: r['total'] as int,
  };

  Future<String> createOrder(
    String company,
    String id,
    String customer,
    String? vehicle,
    int? odometer,
    DateTime? promised,
    String complaint,
  ) => _c.rpc<String>(
    'create_service_order',
    params: {
      'p_company': company,
      'p_id': id,
      'p_customer': customer,
      'p_vehicle': vehicle,
      'p_odometer': odometer,
      'p_promised_at': promised?.toUtc().toIso8601String(),
      'p_complaint': complaint,
    },
  );

  Future<OrderDetail> order(String id) async {
    final (o, items, photos, checks, history) = await (
      _c.from('service_orders').select('*, customers(*), vehicles(*)').eq('id', id).single(),
      _c
          .from('service_order_items')
          .select('*, employees(name)')
          .eq('order_id', id)
          .order('created_at', ascending: true),
      _c.from('service_order_photos').select().eq('order_id', id).order('created_at', ascending: true),
      _c.from('service_checks').select().eq('order_id', id).order('created_at', ascending: true),
      _c.from('service_order_history').select().eq('order_id', id).order('id', ascending: false),
    ).wait;
    return OrderDetail(o, items, photos, checks, history);
  }

  Future<void> _call(String fn, Json params) => _c.rpc<void>(fn, params: params);

  Future<void> updateOrder(
    Json o,
    int? odometer,
    DateTime? promised,
    String complaint,
    String diagnosis,
    String notes,
  ) => _call('update_service_order', {
    'p_order': o['id'],
    'p_version': o['version'],
    'p_odometer': odometer,
    'p_promised_at': promised?.toUtc().toIso8601String(),
    'p_complaint': complaint,
    'p_diagnosis': diagnosis,
    'p_notes': notes,
  });

  Future<void> setDiscount(Json o, int cents) =>
      _call('set_order_discount', {'p_order': o['id'], 'p_version': o['version'], 'p_discount_cents': cents});

  Future<void> saveItem(String order, String id, Json f) => _call('save_order_item', {
    'p_order': order,
    'p_id': id,
    'p_kind': f['kind'],
    'p_catalog_item': f['catalog_item_id'],
    'p_description': f['description'],
    'p_unit': f['unit'],
    'p_quantity': f['quantity'],
    'p_unit_price_cents': f['unit_price_cents'],
    'p_executor': f['executor_id'],
  });

  Future<void> deleteItem(String id) => _call('delete_order_item', {'p_item': id});

  Future<void> approveOrder(Json o, String who, String method) => _call('approve_order', {
    'p_order': o['id'],
    'p_version': o['version'],
    'p_customer_name': who,
    'p_method': method,
  });

  Future<void> setStatus(Json o, String to, [String? note]) =>
      _call('set_order_status', {'p_order': o['id'], 'p_version': o['version'], 'p_to': to, 'p_note': note});

  Future<void> execute(String item, {required bool done, String? notes}) =>
      _call('execute_service', {'p_item': item, 'p_done': done, 'p_notes': notes});

  Future<void> check(String item, {required bool approved, required String notes, String? selfReason}) =>
      _call('check_service', {'p_item': item, 'p_approved': approved, 'p_notes': notes, 'p_self_reason': selfReason});

  StorageFileApi get _photos => _c.storage.from('os-photos');

  Future<void> addPhoto(Json order, Uint8List bytes, String mime, String caption) async {
    final ext = {'image/png': 'png', 'image/webp': 'webp'}[mime] ?? 'jpg';
    final path = '${order['company_id']}/${order['id']}/${newId()}.$ext';
    await _photos.uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
    await _call('add_order_photo', {'p_order': order['id'], 'p_item': null, 'p_path': path, 'p_caption': caption});
  }

  Future<Uint8List> photo(String path) => _photos.download(path);

  /// Apaga primeiro o registro: se a rede cair, sobra só um arquivo sem uso.
  Future<void> deletePhoto(Json photo) async {
    await _call('delete_order_photo', {'p_photo': photo['id']});
    await _photos.remove([photo['path'] as String]);
  }
}

class OrderDetail {
  OrderDetail(this.order, this.items, this.photos, this.checks, this.history);
  final Json order;
  final List<Json> items, photos, checks, history;

  String get status => order['status'] as String;
  bool get closed => closedStatuses.contains(status);
  int get total => order['total_cents'] as int;

  /// O cliente ainda não aprovou, ou o valor subiu depois.
  bool get needsApproval => total > (order['approved_total_cents'] as int? ?? -1);
  bool get allChecked => items.where((i) => i['kind'] == 'service').every((i) => i['exec_status'] == 'approved');
}
