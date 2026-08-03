import { Server } from 'http';
import app, { setShuttingDown } from './app';
import { config } from './config';
import { connectDatabase, disconnectDatabase } from './config/database';
import { getRedisClient, disconnectRedis } from './config/redis';

let server: Server | null = null;

const SHUTDOWN_TIMEOUT_MS = 15000;

const startServer = async () => {
  await connectDatabase();

  try {
    getRedisClient();
  } catch (error) {
    console.error('Redis 客户端初始化失败，将在后台重试:', error);
  }

  server = app.listen(config.port, () => {
    console.log(`服务器运行在端口 ${config.port}`);
    console.log(`环境: ${config.nodeEnv}`);
  });
};

const gracefulShutdown = async (signal: string) => {
  console.log(`收到 ${signal} 信号，开始优雅停机...`);

  setShuttingDown(true);

  const forceExitTimer = setTimeout(() => {
    console.error(`优雅停机超时（${SHUTDOWN_TIMEOUT_MS}ms），强制退出`);
    process.exit(1);
  }, SHUTDOWN_TIMEOUT_MS);
  forceExitTimer.unref();

  if (server) {
    await new Promise<void>((resolve) => {
      server!.close((err) => {
        if (err) {
          console.error('关闭 HTTP 服务器时出错:', err.message);
        } else {
          console.log('HTTP 服务器已关闭，在途请求已处理完成');
        }
        resolve();
      });
    });
  }

  await Promise.allSettled([disconnectDatabase(), disconnectRedis()]);

  clearTimeout(forceExitTimer);
  console.log('优雅停机完成，进程退出');
  process.exit(0);
};

process.on('SIGTERM', () => {
  gracefulShutdown('SIGTERM').catch((err) => {
    console.error('优雅停机异常:', err);
    process.exit(1);
  });
});

process.on('SIGINT', () => {
  gracefulShutdown('SIGINT').catch((err) => {
    console.error('优雅停机异常:', err);
    process.exit(1);
  });
});

process.on('uncaughtException', (err) => {
  console.error('未捕获的异常:', err);
});

process.on('unhandledRejection', (reason) => {
  console.error('未处理的 Promise 拒绝:', reason);
});

startServer().catch((error) => {
  console.error('服务器启动失败:', error);
  process.exit(1);
});
