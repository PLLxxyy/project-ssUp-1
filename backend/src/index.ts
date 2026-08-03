import http from 'http';
import net from 'net';
import app from './app';
import { config } from './config';
import { connectDatabase, disconnectDatabase } from './config/database';
import { getRedisClient, disconnectRedis } from './config/redis';

const SHUTDOWN_TIMEOUT_MS = 15000;

let server: http.Server;
let shuttingDown = false;

const startServer = async () => {
  await connectDatabase();

  try {
    getRedisClient();
  } catch (error) {
    console.error('Redis 客户端初始化失败，服务将降级运行并持续重试:', error);
  }

  server = app.listen(config.port, () => {
    console.log(`服务器运行在端口 ${config.port}`);
    console.log(`环境: ${config.nodeEnv}`);
  });

  server.keepAliveTimeout = 65000;
  server.headersTimeout = 66000;
};

const closeIdleConnections = () => {
  const sockets = (server as any)._connections as Map<unknown, net.Socket> | undefined;
  if (!sockets) return;
  for (const socket of sockets.values()) {
    if (!(socket as any)._httpMessage) {
      socket.end();
      socket.destroy();
    }
  }
};

const shutdown = async (signal: string) => {
  if (shuttingDown) {
    console.warn(`已在关闭流程中，忽略 ${signal}`);
    return;
  }
  shuttingDown = true;
  console.log(`收到 ${signal} 信号，开始优雅停机...`);

  app.locals.shuttingDown = true;
  closeIdleConnections();

  const forceExitTimer = setTimeout(() => {
    console.error(`在 ${SHUTDOWN_TIMEOUT_MS}ms 内未完成停机，强制退出`);
    process.exit(1);
  }, SHUTDOWN_TIMEOUT_MS);
  forceExitTimer.unref();

  try {
    await new Promise<void>((resolve, reject) => {
      server.close((err) => (err ? reject(err) : resolve()));
    });
    console.log('HTTP 服务已关闭，在途请求已处理完毕');
  } catch (error) {
    console.error('关闭 HTTP 服务时出错:', error);
  }

  try {
    await disconnectDatabase();
  } catch (error) {
    console.error('关闭 MongoDB 连接时出错:', error);
  }

  try {
    await disconnectRedis();
  } catch (error) {
    console.error('关闭 Redis 连接时出错:', error);
  }

  clearTimeout(forceExitTimer);
  console.log('优雅停机完成，退出进程');
  process.exit(0);
};

process.on('SIGTERM', () => {
  void shutdown('SIGTERM');
});

process.on('SIGINT', () => {
  void shutdown('SIGINT');
});

process.on('uncaughtException', (error) => {
  console.error('未捕获的异常:', error);
});

process.on('unhandledRejection', (reason) => {
  console.error('未处理的 Promise 拒绝:', reason);
});

void startServer();

export { app, server };
