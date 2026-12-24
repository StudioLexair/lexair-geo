import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'local_db_checks.dart';
import 'local_identity.dart';
import 'runtime_secrets.dart';
import 'runtime_exceptions.dart';

/// Plan de arranque del servidor integrado (solo plataforma Windows).
class LocalRuntimePlan {
  const LocalRuntimePlan({
    required this.baseDir,
    required this.pgBin,
    required this.nodeExe,
    required this.apiEntry,
    required this.sqlCatalogo,
    required this.puertoApi,
    required this.puertoBd,
  });

  final String baseDir;
  final String pgBin;
  final String nodeExe;
  final String apiEntry;
  final String sqlCatalogo;
  final int puertoApi;
  final int puertoBd;

  String get serverUrl => 'http://127.0.0.1:$puertoApi';
}

const String _dbUser = 'lexair';
const String _dbName = 'lexair_geo';
const String _dbApiUser = 'vigia_local_api';

// Mantiene abiertos los canales de stdin de los procesos propios mientras
// viva este cliente. El cierre de esos canales hace que cada servicio termine.
final Set<Process> _procesosPropios = {};
void _vigilarProceso(Process process) {
  _procesosPropios.add(process);
  process.stdout.listen((_) {});
  process.stderr.listen((_) {});
  unawaited(process.exitCode.then<void>((_) {
    _procesosPropios.remove(process);
  }));
}

/// Configuración local opcional del servidor integrado
/// (%LOCALAPPDATA%\VIGIA\servidor-local.json): { "puertoApi": 3000,
/// "puertoBD": 5433, "usuarioAdmin": "...", "claveAdmin": "..." }.
Map<String, dynamic> _configLocal() {
  try {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null) {
      final f = File('$local\\VIGIA\\servidor-local.json');
      if (f.existsSync()) {
        final dec = jsonDecode(f.readAsStringSync());
        if (dec is Map<String, dynamic>) return dec;
      }
    }
  } catch (_) {}
  return const {};
}

(int, int) _puertosConfigurados(Map<String, dynamic> cfg) {
  final api = (cfg['puertoApi'] as num?)?.toInt() ?? 3000;
  final bd = (cfg['puertoBD'] as num?)?.toInt() ?? 5433;
  return (api.clamp(1024, 65000), bd.clamp(1024, 65000));
}

/// ¿Hay un PostgreSQL respondiendo en ese puerto? (puede ser una copia
/// anterior nuestra que sigue viva: se reutiliza en vez de fallar).
Future<bool> _pgListo(int port) async {
  return _esperarPuerto(port, const Duration(milliseconds: 1200));
}

Future<bool> _puertoLibre(int port) async {
  try {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    await s.close();
    return true;
  } catch (_) {
    return false;
  }
}

/// Guarda la configuración local del modo integrado (puertos fijos y cuenta
/// inicial). Con valor null se elimina esa clave del fichero.
Future<void> guardarConfigLocal({
  int? puertoApi,
  int? puertoBd,
  String? usuarioAdmin,
  String? claveAdmin,
}) async {
  final local = Platform.environment['LOCALAPPDATA'];
  if (local == null) return;
  final dir = Directory('$local\\VIGIA');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final f = File('$local\\VIGIA\\servidor-local.json');
  Map<String, dynamic> actual = {};
  if (f.existsSync()) {
    try {
      final d = jsonDecode(f.readAsStringSync());
      if (d is Map<String, dynamic>) actual = d;
    } catch (_) {}
  }
  void set(String k, String? v, int? n) {
    if (n != null) {
      actual[k] = n;
    } else if (v != null && v.trim().isNotEmpty) {
      actual[k] = v.trim();
    } else {
      actual.remove(k);
    }
  }

  set('puertoApi', null, puertoApi);
  set('puertoBd', null, puertoBd);
  set('usuarioAdmin', usuarioAdmin, null);
  set('claveAdmin', claveAdmin, null);
  const enc = JsonEncoder.withIndent('  ');
  await f.writeAsString(enc.convert(actual));
}

/// Detecta el paquete del servidor integrado junto al ejecutable.
Future<LocalRuntimePlan?> detectServidorIntegrado() async {
  if (!Platform.isWindows) return null;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final base = '$exeDir\\servidor';
  final pgBin = '$base\\pg\\bin';
  final plan = LocalRuntimePlan(
    baseDir: base,
    pgBin: pgBin,
    nodeExe: '$base\\node\\node.exe',
    apiEntry: '$base\\api\\dist\\index.js',
    sqlCatalogo: '$base\\sql\\cargar_catalogo.sql',
    puertoApi: 3000,
    puertoBd: 5433,
  );
  if (!File('$pgBin\\initdb.exe').existsSync()) return null;
  if (!File('$base\\node\\node.exe').existsSync()) return null;
  if (!File(plan.apiEntry).existsSync()) return null;
  return plan;
}

/// Arranca toda la pila integrada. Idempotente y con registro.
/// [onPaso] notifica ('bd'|'esquema'|'catalogo'|'cuenta'|'api', estado) con
/// estado en {'iniciando','listo','omitido','error'}; [onLog] el detalle.
Future<LocalRuntimePlan?> ensureServidorIntegrado({
  void Function(String)? onLog,
  void Function(String paso, String estado)? onPaso,
  String? usuarioInicial,
  String? claveInicial,
}) async {
  final base = await detectServidorIntegrado();
  if (base == null) return null;
  void log(String m) {
    onLog?.call(m);
    // Registro de arranque sin datos de fichas, útil si la ventana se tapa.
    try {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local != null) {
        final f = File('$local\\VIGIA\\logs\\arranque.log');
        f.parent.createSync(recursive: true);
        f.writeAsStringSync('$m\n', mode: FileMode.append, flush: true);
      }
    } catch (_) {}
  }
  final completados = <String>{};
  void paso(String k, String e) {
    if (e == 'listo' || e == 'omitido') completados.add(k);
    onPaso?.call(k, e);
  }

  // La respuesta /health no demuestra identidad. Cada arranque selecciona
  // un puerto libre y solo acepta la prueba del API que él mismo inició.
  final cfg = _puertosConfigurados(_configLocal());
  log('Buscando puertos libres (API desde ${cfg.$1}, base desde ${cfg.$2})…');
  var puertoApi = -1;
  for (var p = cfg.$1; p <= cfg.$1 + 25; p++) {
    if (await _puertoLibre(p)) {
      puertoApi = p;
      break;
    }
  }
  if (puertoApi < 0) throw Exception('No hay puertos libres para el servidor');
  var puertoBd = -1;
  var reusarBd = false;
  for (var p = cfg.$2; p <= cfg.$2 + 25; p++) {
    if (await _puertoLibre(p)) {
      puertoBd = p;
      break;
    }
    if (await _pgListo(p)) {
      puertoBd = p;
      reusarBd = true;
      break;
    }
  }
  if (puertoBd < 0) throw Exception('No hay puertos libres para la base de datos');
  if (reusarBd) {
    log('Comprobando base de datos ya en marcha (puerto $puertoBd)…');
  } else if (puertoApi != cfg.$1 || puertoBd != cfg.$2) {
    log('Puerto configurado ocupado por otra aplicación: se usará API $puertoApi y base $puertoBd');
  }

  final plan = LocalRuntimePlan(
    baseDir: base.baseDir, pgBin: base.pgBin, nodeExe: base.nodeExe,
    apiEntry: base.apiEntry, sqlCatalogo: base.sqlCatalogo,
    puertoApi: puertoApi, puertoBd: puertoBd,
  );

  final local = Platform.environment['LOCALAPPDATA'] ?? '${plan.baseDir}\\datos';
  final dataDir = '$local\\VIGIA\\datos';
  final logDir = '$local\\VIGIA\\logs';
  Directory(dataDir).createSync(recursive: true);
  Directory(logDir).createSync(recursive: true);
  final dbUrl = 'postgres://$_dbUser@127.0.0.1:$puertoBd/$_dbName';
  final apiDbUrl = 'postgres://$_dbApiUser@127.0.0.1:$puertoBd/$_dbName';
  final jwtSecret = generarSecretoSesion();
  final instanceSecret = generarSecretoSesion();
  final env = {
    ...Map.fromEntries(Platform.environment.entries.where(
      (entry) => !entry.key.toUpperCase().startsWith('PG') &&
          entry.key.toUpperCase() != 'MIGRATION_DATABASE_URL' &&
          entry.key.toUpperCase() != 'NODE_OPTIONS',
    )),
    'PGPORT': '$puertoBd',
    'PGHOST': '127.0.0.1',
    'PGUSER': _dbUser,
    'PGDATABASE': _dbName,
    'PGCLIENTENCODING': 'UTF8',
    // El proceso de PostgreSQL debe encontrar sus DLL sin depender del PATH
    // de la máquina o del usuario que inició la aplicación.
    'PATH': '${plan.pgBin};${Platform.environment['PATH'] ?? ''}',
  };

  try {
    // 1 · Inicializar el clúster la primera vez.
    paso('bd', 'iniciando');
    if (!File('$dataDir\\PG_VERSION').existsSync()) {
      log('Inicializando base de datos local (solo la primera vez)…');
      final r = _run('${plan.pgBin}\\initdb.exe',
          ['-D', dataDir, '-U', _dbUser, '-A', 'trust', '-E', 'UTF8', '--locale=C'], env: env);
      if (r.exitCode != 0) throw Exception('initdb falló: ${_tail(r)}');
    }

    // 2 · Levantar PostgreSQL.
    log('Iniciando base de datos local (puerto $puertoBd)…');
    // Nunca utilizar un servidor ajeno simplemente porque ocupa el puerto.
    if (reusarBd) {
      final estado = _run('${plan.pgBin}\\pg_ctl.exe', ['-D', dataDir, 'status'], env: env);
      final pid = File('$dataDir\\postmaster.pid');
      final lineas = pid.existsSync() ? pid.readAsLinesSync() : <String>[];
      final puertoPropio = lineas.length > 3 ? int.tryParse(lineas[3].trim()) : null;
      if (estado.exitCode != 0 || puertoPropio != puertoBd) {
        throw Exception('El puerto de la base de datos está ocupado por otro servicio.');
      }
      log('Base de datos propia ya en marcha.');
    } else {
      // El modo normal usa CREATE_NO_WINDOW en Windows. El servidor hereda
      // las tuberías: Process.run espera su cierre y se queda bloqueado aun
      // cuando pg_ctl ya terminó. Esperamos solo el código de pg_ctl y
      // drenamos ambas salidas, sin esperar a que termine PostgreSQL.
      final inicioPg = await Process.start(
        '${plan.pgBin}\\pg_ctl.exe',
        ['-D', dataDir, '-o', '-p $puertoBd', '-l', '$logDir\\postgresql.log', '-w', 'start'],
        environment: env,
        includeParentEnvironment: false,
      );
      final salidaPg = StringBuffer();
      void guardarSalida(List<int> bytes) {
        if (salidaPg.length < 4000) {
          salidaPg.write(const Utf8Codec(allowMalformed: true).decode(bytes));
        }
      }
      inicioPg.stdout.listen(guardarSalida);
      inicioPg.stderr.listen(guardarSalida);
      final codigoPg = await inicioPg.exitCode.timeout(const Duration(seconds: 75));
      if (codigoPg != 0) {
        throw Exception('No se pudo iniciar la base de datos: $salidaPg');
      }
    }
    if (!await _esperarPuerto(puertoBd, const Duration(seconds: 60))) {
      throw Exception('La base de datos no abrió el puerto $puertoBd (ver $logDir)');
    }

    // 3 · Base de datos + extensiones. Ignorar archivos psqlrc y errores SQL.
    ProcessResult consultar(String database, String sql) => _run(
      '${plan.pgBin}\\psql.exe',
      ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', '$puertoBd',
        '-U', _dbUser, '-d', database, '-tAc', sql],
      env: env,
    );
    final hayDb = existeBaseLocal(consultar(
      'postgres', "SELECT 1 FROM pg_database WHERE datname='$_dbName'",
    ));
    if (!hayDb) {
      log('Creando base de datos…');
      final r = _run('${plan.pgBin}\\createdb.exe',
          ['-w', '-h', '127.0.0.1', '-p', '$puertoBd', '-U', _dbUser, _dbName], env: env);
      if (r.exitCode != 0) throw Exception('createdb falló: ${_tail(r)}');
    }
    final extCount = contarFilasLocal(consultar(
      _dbName, "SELECT count(*) FROM pg_extension WHERE extname IN ('postgis','pg_trgm','unaccent')",
    ), 'comprobar las extensiones');
    if (extCount < 3) {
      log('Instalando extensiones geográficas…');
      final r = _run('${plan.pgBin}\\psql.exe',
          ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', '$puertoBd', '-U', _dbUser, '-d', _dbName, '-c',
           'CREATE EXTENSION IF NOT EXISTS postgis; CREATE EXTENSION IF NOT EXISTS pg_trgm; CREATE EXTENSION IF NOT EXISTS unaccent;'], env: env);
      if (r.exitCode != 0) throw Exception('Extensiones fallaron: ${_tail(r)}');
    }
    paso('bd', 'listo');

    // 4 · Migraciones.
    paso('esquema', 'iniciando');
    log('Aplicando esquema y migraciones…');
    final mig = _run(plan.nodeExe, ['api/dist/cli/migrate.js'],
        workingDirectory: plan.baseDir,
        env: {...env, 'DATABASE_URL': dbUrl, 'MIGRATION_DATABASE_URL': dbUrl, 'JWT_SECRET': jwtSecret,
          'MIGRATIONS_DIR': '${plan.baseDir}\\sql\\migrations', 'NODE_ENV': 'production'});
    if (mig.exitCode != 0) throw Exception('Migraciones fallaron: ${_tail(mig)}');
    paso('esquema', 'listo');

    // El API no necesita usar el propietario/superusuario que migra la base.
    // La autenticación sigue siendo trust: esto limita privilegios del proceso,
    // NO protege frente a otro proceso local que se haga pasar por ese rol.
    log('Preparando rol limitado para el servidor local…');
    final rol = _run('${plan.pgBin}\\psql.exe',
      ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', '$puertoBd',
       '-U', _dbUser, '-d', _dbName, '-c', r'''
DO $vigia$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'vigia_local_api' AND
       (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls OR NOT rolcanlogin OR NOT rolinherit)) THEN
    RAISE EXCEPTION 'El rol local existente tiene atributos incompatibles';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_auth_members m
      JOIN pg_roles member ON member.oid = m.member
      JOIN pg_roles parent ON parent.oid = m.roleid
      WHERE member.rolname = 'vigia_local_api' AND parent.rolname <> 'lexair_api') THEN
    RAISE EXCEPTION 'El rol local existente pertenece a roles inesperados';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'vigia_local_api') THEN
    CREATE ROLE vigia_local_api LOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
  END IF;
  GRANT lexair_api TO vigia_local_api;
END
$vigia$;'''], env: env);
    if (rol.exitCode != 0) throw Exception('No se pudo preparar el rol limitado: ${_tail(rol)}');

    // 5 · Catálogo del territorio (si está vacío).
    paso('catalogo', 'iniciando');
    final munis = contarFilasLocal(consultar(
      _dbName, 'SELECT count(*) FROM geo.municipalities',
    ), 'comprobar el catálogo');
    if (munis == 0) {
      log('Cargando catálogo del territorio (13 municipios, calles y alias)…');
      final r = _run('${plan.pgBin}\\psql.exe',
          ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', '$puertoBd', '-U', _dbUser, '-d', _dbName, '-f', plan.sqlCatalogo], env: env);
      if (r.exitCode != 0) throw Exception('Catálogo falló: ${_tail(r)}');
    } else {
      paso('catalogo', 'omitido');
      log('Catálogo del territorio ya cargado.');
    }
    if (munis == 0) paso('catalogo', 'listo');

    // El catálogo de vías es independiente del catálogo antiguo y también se
    // instala en una base ya existente. Nunca modifica ubicaciones personales.
    final archivoVias = '${plan.baseDir}\\sql\\cargar_vias.sql';
    if (!File(archivoVias).existsSync()) {
      log('AVISO: falta el catálogo de vías; la búsqueda entre calles no estará disponible.');
    } else {
      final totalVias = contarFilasLocal(consultar(
        _dbName, "SELECT count(*) FROM geo.road_segments WHERE source_code='osm_vias_geofabrik'",
      ), 'comprobar el catálogo de vías');
      if (totalVias == 0) {
        log('Cargando vías OSM de Villa Clara para ubicación entre calles…');
        final vias = _run('${plan.pgBin}\\psql.exe',
            ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', '$puertoBd', '-U', _dbUser, '-d', _dbName, '-f', archivoVias], env: env);
        if (vias.exitCode != 0) {
          // La carga SQL es transaccional. No impedir abrir fichas existentes
          // si una base antigua carece de municipios OSM compatibles.
          log('AVISO: no se cargaron las vías; búsqueda entre calles no disponible: ${_tail(vias)}');
        }
      }
    }

    // 6 · Cuenta inicial (solo si no hay usuarios).
    paso('cuenta', 'iniciando');
    final users = contarFilasLocal(consultar(
      _dbName, 'SELECT count(*) FROM identity.users',
    ), 'comprobar las cuentas');
    if (users == 0) {
      // Nunca crear una cuenta desde contraseñas antiguas guardadas en texto
      // claro. Las cuentas ya existentes de versiones anteriores se conservan.
      final usuario = usuarioInicial;
      final clave = claveInicial;
      if (usuario == null || usuario.trim().isEmpty || clave == null || clave.isEmpty) {
        throw const CredencialesInicialesNecesarias();
      }
      log('Creando cuenta inicial…');
      final r = _run(plan.nodeExe,
          ['api/dist/cli/create-admin.js', '--username', usuario.trim()],
          workingDirectory: plan.baseDir,
          env: {...env, 'DATABASE_URL': dbUrl, 'JWT_SECRET': jwtSecret,
                'LEXAIR_ADMIN_PASSWORD': clave, 'NODE_ENV': 'production'});
      if (r.exitCode != 0) throw Exception('create-admin falló: ${_tail(r)}');
    } else {
      paso('cuenta', 'omitido');
    }
    // La contraseña solo se necesita para crear la primera cuenta. No se
    // conserva en texto claro una vez que la cuenta está creada.
    try {
      await retirarClaveInicial(File('$local\\VIGIA\\servidor-local.json'));
    } catch (_) {
      log('No se pudo retirar la contraseña inicial del archivo de configuración.');
    }
    if (users == 0) paso('cuenta', 'listo');

    // 7 · API: se valida un desafío específico, no solo un HTTP 200.
    paso('api', 'iniciando');
    {
      final mapaDir = '${plan.baseDir}\\mapa';
      final mosaicos = '${plan.baseDir}\\tiles\\src\\server.mjs';
      if (!File('$mapaDir\\manifest.json').existsSync() || !File(mosaicos).existsSync()) {
        throw Exception('Falta el mapa local. Reinstale el paquete completo.');
      }
      // Un puerto elegido por el sistema evita usar un servicio desconocido.
      final reserva = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final puertoMapa = reserva.port;
      await reserva.close();
      log('Iniciando mapa local…');
      final procesoMapa = await Process.start(
        plan.nodeExe, [mosaicos],
        workingDirectory: plan.baseDir,
        environment: {...env, 'MAP_DIR': mapaDir, 'HOST': '127.0.0.1', 'PORT': '$puertoMapa',
          'VIGIA_EXIT_ON_PARENT_STDIN_CLOSE': '1'},
        includeParentEnvironment: false,
      );
      _vigilarProceso(procesoMapa);
      if (!await _esperarPuerto(puertoMapa, const Duration(seconds: 20))) {
        procesoMapa.kill();
        throw Exception('No se pudo iniciar el mapa local.');
      }
      log('Iniciando servidor local (puerto $puertoApi)…');
      try {
        final procesoApi = await Process.start(
          plan.nodeExe,
          ['api/dist/index.js'],
          workingDirectory: plan.baseDir,
          environment: {...env, 'DATABASE_URL': apiDbUrl, 'JWT_SECRET': jwtSecret,
              'NODE_ENV': 'production', 'HOST': '127.0.0.1', 'PORT': '$puertoApi',
              'LEXAIR_INSTANCE_SECRET': instanceSecret,
              'VIGIA_EXIT_ON_PARENT_STDIN_CLOSE': '1',
              'MAP_MANIFEST_PATH': '$mapaDir\\manifest.json',
              'TILE_SERVICE_URL': 'http://127.0.0.1:$puertoMapa'},
          includeParentEnvironment: false,
        );
        _vigilarProceso(procesoApi);
        if (!await _esperarApi(plan.serverUrl, instanceSecret, const Duration(seconds: 90))) {
          procesoApi.kill();
          throw Exception('El servidor no respondió en ${plan.serverUrl}');
        }
      } catch (_) {
        procesoMapa.kill();
        rethrow;
      }
    }
    paso('api', 'listo');
    log('Servidor integrado listo en ${plan.serverUrl}');
    return plan;
  } on CredencialesInicialesNecesarias {
    log('Esperando creación de la primera cuenta.');
    rethrow;
  } catch (e) {
    log('ERROR: $e');
    for (final k in const ['bd', 'esquema', 'catalogo', 'cuenta', 'api']) {
      // Solo los pasos que no llegaron a terminar quedan en error.
      if (!completados.contains(k)) onPaso?.call(k, 'error');
    }
    rethrow;
  }
}

ProcessResult _run(String exe, List<String> args,
    {String? workingDirectory, Map<String, String>? env}) {
  return Process.runSync(exe, args,
      workingDirectory: workingDirectory,
      environment: env,
      includeParentEnvironment: env == null,
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: const Utf8Codec(allowMalformed: true),
      runInShell: false);
}

String _tail(ProcessResult r) {
  final s = '${r.stdout}\n${r.stderr}'.trim();
  return s.length > 600 ? '…${s.substring(s.length - 600)}' : s;
}

Future<bool> _esperarPuerto(int port, Duration timeout) async {
  final fin = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(fin)) {
    try {
      final s = await Socket.connect('127.0.0.1', port, timeout: const Duration(seconds: 2));
      s.destroy();
      return true;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
  }
  return false;
}

Future<bool> _esperarApi(String url, String secret, Duration timeout) async {
  final fin = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(fin)) {
    if (await verificarApiPropia(url, secret)) return true;
    await Future<void>.delayed(const Duration(milliseconds: 900));
  }
  return false;
}
