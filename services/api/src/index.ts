import { buildApp } from './app.js';
import { loadConfig } from './config.js';
import { createPool } from './db/pool.js';
import { startClusterRefresher } from './modules/maps/cluster-refresher.js';

async function main(): Promise<void> {
  const cfg = loadConfig();
  const db = createPool(cfg);
  const app = await buildApp(cfg, db);
  const stopRefresher = startClusterRefresher(db, app.ctx.settings, app.log);
  let shuttingDown = false;
  const shutdown = async (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    app.log.info({ signal }, 'Cerrando LEXAIR GEO API');
    stopRefresher();
    await app.close();
    await db.end();
    process.exit(0);
  };
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('SIGINT', () => void shutdown('SIGINT'));
  // Solo para el runtime integrado: el extremo de escritura de stdin lo
  // conserva el cliente. Al cerrarse ese proceso, termina este API propio.
  if (process.env['VIGIA_EXIT_ON_PARENT_STDIN_CLOSE'] === '1') {
    process.stdin.resume();
    process.stdin.once('end', () => void shutdown('parent-stdin-closed'));
    process.stdin.once('error', () => void shutdown('parent-stdin-error'));
  }
  await app.listen({ host: cfg.host, port: cfg.port });
}

main().catch((err) => {
  console.error('No se pudo iniciar el API:', err instanceof Error ? err.message : err);
  process.exit(1);
});
