import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:gestion_time_proyect/domain/entities/day_key.dart';
import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/jira_live.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';
import 'package:gestion_time_proyect/domain/entities/jira_entities.dart';
import 'package:gestion_time_proyect/domain/errors/jira_exceptions.dart';
import 'package:gestion_time_proyect/data/models/jira_timestamp.dart';

/// Consulta de issues de Jira Cloud con un token OAuth.
class JiraApi {
  JiraApi({http.Client? client, this.utcOffset = Duration.zero})
    : _http = client ?? http.Client();

  final http.Client _http;

  /// Zona horaria (desfase respecto a UTC) con la que se escribe `started` en los
  /// worklogs. No cambia el instante, solo cómo se anota (`-0600` para México).
  final Duration utcOffset;

  /// Tareas y subtareas asignadas al usuario dueño del token, sin terminar.
  /// `currentUser()` lo resuelve Jira con el token, así que solo devuelve lo
  /// del usuario que inició sesión.
  static const jql =
      'assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC';

  Future<List<JiraIssue>> assignedToMe({
    required String accessToken,
    required JiraSite site,
  }) async {
    final issues = <JiraIssue>[];
    String? pageToken;
    for (var page = 0; page < 50; page++) {
      final res = await _http.get(
        Uri.https(
          'api.atlassian.com',
          '/ex/jira/${site.id}/rest/api/3/search/jql',
          {
            'jql': jql,
            'fields':
                'summary,description,issuetype,parent,status,timetracking,assignee',
            'maxResults': '100',
            'nextPageToken': ?pageToken,
          },
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode == 401) throw const JiraUnauthorized();
      if (res.statusCode != 200) {
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      for (final raw in (json['issues'] as List? ?? const [])) {
        issues.add(_parseIssue(raw as Map<String, dynamic>, site));
      }
      pageToken = json['nextPageToken'] as String?;
      if (pageToken == null || json['isLast'] == true) break;
    }
    return issues;
  }

  /// Registra tiempo (worklog) en un issue. El comentario, si existe, va en
  /// ADF, que es lo que exige la API v3.
  Future<void> addWorklog({
    required String accessToken,
    required JiraSite site,
    required String issueKey,
    required int seconds,
    required DateTime started,
    String comment = '',
  }) async {
    final text = comment.trim();
    final res = await _http.post(
      Uri.https(
        'api.atlassian.com',
        '/ex/jira/${site.id}/rest/api/3/issue/$issueKey/worklog',
      ),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'timeSpentSeconds': seconds,
        'started': jiraTimestamp(started, offset: utcOffset),
        if (text.isNotEmpty)
          'comment': {
            'type': 'doc',
            'version': 1,
            'content': [
              {
                'type': 'paragraph',
                'content': [
                  {'type': 'text', 'text': text},
                ],
              },
            ],
          },
      }),
    );
    switch (res.statusCode) {
      case 200 || 201:
        return;
      case 401:
        throw const JiraUnauthorized();
      case 403:
        throw JiraApiException(
          'No tienes permiso para registrar tiempo en $issueKey, o la sesión '
          'no tiene permiso de escritura. Cierra sesión e inicia de nuevo.',
        );
      case 404:
        throw JiraApiException('$issueKey no existe o no tienes acceso a él.');
      default:
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
        );
    }
  }

  /// Cambios de estado que Jira permite ahora a este issue (según su flujo de trabajo).
  Future<List<JiraTransition>> transitionsFor({
    required String accessToken,
    required JiraSite site,
    required String issueKey,
  }) async {
    final res = await _http.get(
      Uri.https(
        'api.atlassian.com',
        '/ex/jira/${site.id}/rest/api/3/issue/$issueKey/transitions',
      ),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
      },
    );
    switch (res.statusCode) {
      case 200:
        final list =
            (jsonDecode(res.body) as Map<String, dynamic>)['transitions']
                as List? ??
            const [];
        return [
          for (final raw in list.whereType<Map>())
            if (raw['id'] != null && (raw['to'] as Map?)?['name'] != null)
              JiraTransition(
                id: raw['id'].toString(),
                name: (raw['name'] ?? (raw['to'] as Map)['name']).toString(),
                toStatus: (raw['to'] as Map)['name'] as String,
                toCategory:
                    ((raw['to'] as Map)['statusCategory'] as Map?)?['key']
                        as String?,
              ),
        ];
      case 401:
        throw const JiraUnauthorized();
      case 403:
        throw JiraApiException(
          'No tienes permiso para ver los estados de $issueKey, o la sesión no '
          'tiene permiso de escritura. Cierra sesión e inicia de nuevo.',
        );
      case 404:
        throw JiraApiException('$issueKey no existe o no tienes acceso a él.');
      default:
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
        );
    }
  }

  /// Ejecuta una transición (cambia el estado del issue).
  Future<void> transition({
    required String accessToken,
    required JiraSite site,
    required String issueKey,
    required String transitionId,
  }) async {
    final res = await _http.post(
      Uri.https(
        'api.atlassian.com',
        '/ex/jira/${site.id}/rest/api/3/issue/$issueKey/transitions',
      ),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'transition': {'id': transitionId},
      }),
    );
    switch (res.statusCode) {
      case 200 || 204:
        return;
      case 401:
        throw const JiraUnauthorized();
      case 403:
        throw JiraApiException(
          'No tienes permiso para cambiar el estado de $issueKey, o la sesión '
          'no tiene permiso de escritura. Cierra sesión e inicia de nuevo.',
        );
      case 404:
        throw JiraApiException('$issueKey no existe o no tienes acceso a él.');
      case 400:
        final detail = _errorDetail(res.body);
        throw JiraApiException(
          'Jira pide datos adicionales para este cambio de estado'
          '${detail.isEmpty ? '' : ' ($detail)'}. Hazlo desde Jira.',
        );
      default:
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
        );
    }
  }

  static JiraIssue _parseIssue(Map<String, dynamic> raw, JiraSite site) {
    final key = raw['key'] as String;
    final fields = (raw['fields'] as Map<String, dynamic>?) ?? const {};
    final isSubtask = (fields['issuetype'] as Map?)?['subtask'] == true;
    final parentKey = _parentKeyOf(fields['parent']);
    final status = _parseStatus(fields['status']);
    final tracking = _parseTracking(fields['timetracking']);
    final type = _parseIssueType(fields['issuetype']);
    return JiraIssue(
      key: key,
      summary: (fields['summary'] as String?) ?? '',
      description: adfToText(fields['description']),
      url: '${site.url}/browse/$key',
      parentKey: parentKey,
      isSubtask: isSubtask,
      status: status?.status,
      statusCategory: status?.category,
      estimateSeconds: tracking.estimate,
      remainingSeconds: tracking.remaining,
      spentSeconds: tracking.spent,
      issueType: type?.name,
      issueTypeIconUrl: type?.iconUrl,
      issueTypeLevel: type?.level,
      assigneeId: _accountIdOf(fields['assignee']),
    );
  }

  /// `fields.parent` → clave del padre, sea cual sea su tipo. `null` si no tiene.
  static String? _parentKeyOf(Object? parent) {
    if (parent is! Map) return null;
    final key = parent['key'];
    return key is String && key.isNotEmpty ? key : null;
  }

  static String? _accountIdOf(Object? user) {
    if (user is! Map) return null;
    final id = user['accountId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  /// `fields.issuetype` → nombre, URL del icono y nivel de jerarquía (−1 subtarea,
  /// 0 estándar, 1+ épica). Si Jira no informa el nivel pero marca `subtask`, es −1.
  static ({String name, String? iconUrl, int? level})? _parseIssueType(
    Object? raw,
  ) {
    if (raw is! Map) return null;
    final name = raw['name'];
    if (name is! String || name.isEmpty) return null;
    final icon = raw['iconUrl'];
    final level =
        (raw['hierarchyLevel'] as num?)?.toInt() ??
        (raw['subtask'] == true ? -1 : null);
    return (
      name: name,
      iconUrl: icon is String && icon.isNotEmpty ? icon : null,
      level: level,
    );
  }

  /// Id del avatar del tipo de ticket dentro de la URL de su icono
  /// (`…/universal_avatar/view/type/issuetype/avatar/10318` o `…viewavatar?avatarId=10318`).
  /// `null` si la URL no trae un id (p. ej. un icono estático antiguo).
  static String? avatarIdOf(String? iconUrl) {
    if (iconUrl == null) return null;
    final m =
        RegExp(r'/avatar/(\d+)').firstMatch(iconUrl) ??
        RegExp(r'[?&]avatarId=(\d+)').firstMatch(iconUrl);
    return m?.group(1);
  }

  /// Descarga el icono (PNG) de un tipo de ticket. La URL que da Jira apunta a
  /// `<sitio>.atlassian.net`, que no acepta el token OAuth: se pide el mismo avatar por
  /// la pasarela `api.atlassian.com`. Es un adorno, así que cualquier fallo (sin id,
  /// sin permiso, no es una imagen, red caída) devuelve `null` y nunca lanza: no debe
  /// provocar un refresco de sesión ni un error visible.
  Future<Uint8List?> issueTypeIcon({
    required String accessToken,
    required JiraSite site,
    required String iconUrl,
  }) async {
    final id = avatarIdOf(iconUrl);
    if (id == null) return null;
    try {
      final res = await _http.get(
        Uri.https(
          'api.atlassian.com',
          '/ex/jira/${site.id}/rest/api/3/universal_avatar/view/type/issuetype/avatar/$id',
          {'size': 'medium', 'format': 'png'},
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'image/png',
        },
      );
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final type = res.headers['content-type'] ?? '';
      if (!type.startsWith('image/') || type.contains('svg')) return null;
      return res.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// `fields.timetracking` → segundos. El campo falta si el seguimiento de tiempo
  /// está desactivado en el proyecto; los valores faltan si no hay estimación o
  /// aún no se registró nada. Se conserva esa diferencia (`null`, no 0).
  static ({int? estimate, int? remaining, int? spent}) _parseTracking(
    Object? raw,
  ) {
    if (raw is! Map) return (estimate: null, remaining: null, spent: null);
    int? secs(String key) => (raw[key] as num?)?.toInt();
    return (
      estimate: secs('originalEstimateSeconds'),
      remaining: secs('remainingEstimateSeconds'),
      spent: secs('timeSpentSeconds'),
    );
  }

  /// `fields.status` → nombre y categoría (`statusCategory.key`).
  static ({String status, String? category})? _parseStatus(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    if (name is! String || name.isEmpty) return null;
    final category = raw['statusCategory'];
    return (
      status: name,
      category: category is Map ? category['key'] as String? : null,
    );
  }

  /// Claves con forma de issue de Jira (`ABC-12`). Se valida antes de armar el
  /// JQL para no interpolar texto arbitrario.
  static final _issueKey = RegExp(r'^[A-Za-z][A-Za-z0-9_]*-\d+$');

  /// Lee issues por clave (`key in (...)`) en grupos de 50 y entrega cada uno a `onIssue`.
  /// Si una clave ya no existe (o no hay acceso), Jira rechaza toda la consulta con 400: se
  /// divide el grupo a la mitad hasta aislarla, y esa clave simplemente no aparece.
  Future<void> _searchByKeys({
    required String accessToken,
    required JiraSite site,
    required Iterable<String> keys,
    required String fields,
    required void Function(Map<String, dynamic> issue) onIssue,
  }) async {
    Future<void> fetch(List<String> chunk) async {
      if (chunk.isEmpty) return;
      final res = await _http.get(
        Uri.https(
          'api.atlassian.com',
          '/ex/jira/${site.id}/rest/api/3/search/jql',
          {
            'jql': 'key in (${chunk.join(',')})',
            'fields': fields,
            'maxResults': '100',
          },
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode == 401) throw const JiraUnauthorized();
      if (res.statusCode == 400 && chunk.length > 1) {
        final mid = chunk.length ~/ 2;
        await fetch(chunk.sublist(0, mid));
        await fetch(chunk.sublist(mid));
        return;
      }
      if (res.statusCode == 400) return; // clave inexistente o sin acceso
      if (res.statusCode != 200) {
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
          statusCode: res.statusCode,
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      for (final raw in (json['issues'] as List? ?? const [])) {
        onIssue(raw as Map<String, dynamic>);
      }
    }

    final valid = keys.where(_issueKey.hasMatch).toSet().toList();
    for (var i = 0; i < valid.length; i += 50) {
      await fetch(
        valid.sublist(i, i + 50 > valid.length ? valid.length : i + 50),
      );
    }
  }

  /// Estado, seguimiento de tiempo, tipo y padre actuales de varios issues por clave, aunque
  /// ya no estén asignados al usuario ni sean pendientes.
  Future<Map<String, JiraLive>> liveInfoFor({
    required String accessToken,
    required JiraSite site,
    required Iterable<String> keys,
  }) async {
    final result = <String, JiraLive>{};
    await _searchByKeys(
      accessToken: accessToken,
      site: site,
      keys: keys,
      fields: 'status,timetracking,issuetype,parent',
      onIssue: (issue) {
        final fields = issue['fields'] as Map<String, dynamic>?;
        final status = _parseStatus(fields?['status']);
        if (status == null) return;
        final t = _parseTracking(fields?['timetracking']);
        final type = _parseIssueType(fields?['issuetype']);
        result[issue['key'] as String] = JiraLive(
          status: status.status,
          category: status.category,
          estimateSeconds: t.estimate,
          remainingSeconds: t.remaining,
          spentSeconds: t.spent,
          issueType: type?.name,
          issueTypeIconUrl: type?.iconUrl,
          issueTypeLevel: type?.level,
          parent: JiraParentField(_parentKeyOf(fields?['parent'])),
        );
      },
    );
    return result;
  }

  /// Datos de los tickets que son ancestros de los de la lista pero no están en ella (la
  /// historia o la épica de una tarea), para dibujarlos como cabecera de grupo. Una clave que
  /// no existe o a la que no hay acceso simplemente no aparece.
  Future<List<JiraGroup>> groupInfoFor({
    required String accessToken,
    required JiraSite site,
    required Iterable<String> keys,
  }) async {
    final result = <JiraGroup>[];
    await _searchByKeys(
      accessToken: accessToken,
      site: site,
      keys: keys,
      fields: 'summary,status,issuetype,parent',
      onIssue: (issue) {
        final key = issue['key'] as String;
        final fields = (issue['fields'] as Map<String, dynamic>?) ?? const {};
        final status = _parseStatus(fields['status']);
        final type = _parseIssueType(fields['issuetype']);
        result.add(
          JiraGroup(
            key: key,
            summary: (fields['summary'] as String?) ?? '',
            url: '${site.url}/browse/$key',
            issueType: type?.name,
            issueTypeIconUrl: type?.iconUrl,
            issueTypeLevel: type?.level,
            status: status?.status,
            statusCategory: status?.category,
            parentKey: _parentKeyOf(fields['parent']),
          ),
        );
      },
    );
    return result;
  }

  /// `accountId` del usuario dueño del token, sacado del `assignee` de un ticket que
  /// tenga asignado (`assignee = currentUser()` garantiza que es él). No se usa `/myself`:
  /// pide otro permiso (`read:jira-user`) y un 401 por falta de permiso se confundiría con
  /// una sesión caducada. `null` si no tiene ningún ticket asignado.
  Future<String?> myAccountId({
    required String accessToken,
    required JiraSite site,
  }) async {
    final res = await _http.get(
      Uri.https(
        'api.atlassian.com',
        '/ex/jira/${site.id}/rest/api/3/search/jql',
        {
          'jql': 'assignee = currentUser() ORDER BY updated DESC',
          'fields': 'assignee',
          'maxResults': '1',
        },
      ),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
      },
    );
    if (res.statusCode == 401) throw const JiraUnauthorized();
    if (res.statusCode != 200) {
      throw JiraApiException(
        'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    for (final raw in (json['issues'] as List? ?? const [])) {
      final fields = (raw as Map<String, dynamic>)['fields'];
      final id = _accountIdOf(fields is Map ? fields['assignee'] : null);
      if (id != null) return id;
    }
    return null;
  }

  /// Registros de trabajo de `accountId` entre `from` y `to` (fechas locales; `to` no
  /// incluido). Se buscan los tickets con registros suyos en esas fechas (con un día de
  /// holgura a cada lado, porque Jira evalúa las fechas en la zona del perfil) y de cada
  /// uno se leen sus worklogs, de 4 en 4. Quien llama recorta por día (`SummarizeWeek`).
  /// Un ticket cuyos worklogs no se pueden leer (403/404) se omite sin tirar el resto.
  Future<List<WorklogEntry>> worklogsOf({
    required String accessToken,
    required JiraSite site,
    required String accountId,
    required DateTime from,
    required DateTime to,
  }) async {
    final before = from.subtract(const Duration(days: 1));
    final jql =
        'worklogAuthor = currentUser() AND worklogDate >= "${dayKey(before)}" '
        'AND worklogDate <= "${dayKey(to)}"';
    final issues = <({String key, String summary})>[];
    String? pageToken;
    for (var page = 0; page < 20; page++) {
      final res = await _http.get(
        Uri.https(
          'api.atlassian.com',
          '/ex/jira/${site.id}/rest/api/3/search/jql',
          {
            'jql': jql,
            'fields': 'summary',
            'maxResults': '100',
            'nextPageToken': ?pageToken,
          },
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode == 401) throw const JiraUnauthorized();
      if (res.statusCode != 200) {
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
          statusCode: res.statusCode,
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      for (final raw in (json['issues'] as List? ?? const [])) {
        final issue = raw as Map<String, dynamic>;
        final fields = issue['fields'];
        issues.add((
          key: issue['key'] as String,
          summary: (fields is Map ? fields['summary'] as String? : null) ?? '',
        ));
      }
      pageToken = json['nextPageToken'] as String?;
      if (pageToken == null || json['isLast'] == true) break;
    }

    final after = before.millisecondsSinceEpoch;
    final until = to.add(const Duration(days: 1)).millisecondsSinceEpoch;
    final entries = <WorklogEntry>[];
    for (var i = 0; i < issues.length; i += 4) {
      final chunk = issues.sublist(
        i,
        i + 4 > issues.length ? issues.length : i + 4,
      );
      final results = await Future.wait([
        for (final issue in chunk)
          _worklogsOfIssue(
            accessToken: accessToken,
            site: site,
            key: issue.key,
            summary: issue.summary,
            accountId: accountId,
            startedAfterMs: after,
            startedBeforeMs: until,
          ),
      ]);
      for (final r in results) {
        entries.addAll(r);
      }
    }
    return entries;
  }

  Future<List<WorklogEntry>> _worklogsOfIssue({
    required String accessToken,
    required JiraSite site,
    required String key,
    required String summary,
    required String accountId,
    required int startedAfterMs,
    required int startedBeforeMs,
  }) async {
    final out = <WorklogEntry>[];
    var startAt = 0;
    for (var page = 0; page < 20; page++) {
      final res = await _http.get(
        Uri.https(
          'api.atlassian.com',
          '/ex/jira/${site.id}/rest/api/3/issue/$key/worklog',
          {
            'startedAfter': '$startedAfterMs',
            'startedBefore': '$startedBeforeMs',
            'startAt': '$startAt',
            'maxResults': '1000',
          },
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode == 401) throw const JiraUnauthorized();
      if (res.statusCode == 403 || res.statusCode == 404) return out;
      if (res.statusCode != 200) {
        throw JiraApiException(
          'Jira respondió ${res.statusCode}: ${_errorDetail(res.body)}',
          statusCode: res.statusCode,
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (json['worklogs'] as List? ?? const []);
      for (final raw in list) {
        final w = raw as Map<String, dynamic>;
        if (_accountIdOf(w['author']) != accountId) continue;
        final started = w['started'];
        final seconds = (w['timeSpentSeconds'] as num?)?.toInt();
        // `2026-12-14T09:00:00.000-0600` → el día es la fecha tal cual la da Jira.
        if (started is! String || started.length < 10 || seconds == null) continue;
        out.add(
          WorklogEntry(
            issueKey: key,
            issueSummary: summary,
            day: started.substring(0, 10),
            seconds: seconds,
          ),
        );
      }
      startAt += list.length;
      final total = (json['total'] as num?)?.toInt() ?? startAt;
      if (list.isEmpty || startAt >= total) break;
    }
    return out;
  }

  static String _errorDetail(String body) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final msgs = [
        ...?(j['errorMessages'] as List?),
        ...?(j['errors'] as Map?)?.values,
      ].join('; ');
      return msgs.isNotEmpty ? msgs : (j['message']?.toString() ?? '');
    } catch (_) {
      return '';
    }
  }
}

/// Convierte la descripción de Jira (Atlassian Document Format) a texto plano.
String adfToText(Object? node) {
  if (node == null) return '';
  if (node is String) return node.trim();
  final buffer = StringBuffer();
  _adf(node, buffer);
  return buffer.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

const _blockTypes = {
  'paragraph',
  'heading',
  'codeBlock',
  'blockquote',
  'listItem',
  'tableRow',
  'panel',
  'rule',
};

void _adf(Object? node, StringBuffer out) {
  if (node is! Map) return;
  final type = node['type'];
  final attrs = (node['attrs'] as Map?) ?? const {};
  switch (type) {
    case 'text':
      out.write(node['text'] ?? '');
      return;
    case 'hardBreak':
      out.write('\n');
      return;
    case 'mention':
      out.write(attrs['text'] ?? '');
      return;
    case 'emoji':
      out.write(attrs['text'] ?? attrs['shortName'] ?? '');
      return;
    case 'inlineCard':
      out.write(attrs['url'] ?? '');
      return;
  }
  if (type == 'listItem') out.write('• ');
  for (final child in (node['content'] as List? ?? const [])) {
    _adf(child, out);
  }
  // Un salto por bloque, sin duplicar (p. ej. párrafo dentro de un listItem).
  if (_blockTypes.contains(type) && !out.toString().endsWith('\n')) {
    out.write('\n');
  }
}
