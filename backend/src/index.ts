import { Server } from 'http';
import app from './app';
import { config } from './config';
import { connectDatabase, disconnectDatabase } from './config/database';
import { getRedisClient, disconnectRedis } from './config/redis';

let server: Server | undefined;
let shuttingDown = false;

const startServer = async () => {
  // 依赖不可用时降级：connectDatabase 不再退出进程，Redis 客户端惰性重连。
  await connectDatabase();
  getRedisClient();

  server = app.listen(config.port, () => {
    console.log(`服务器运行在端口 ${config.port}`);
    console.log(`环境: ${config.nodeEnv}`);
  });
};

/**
 * 优雅停机：
 * 1) 停止接收新连接（server.close 不再 accept 新请求）；
 * 2) 等待在途请求处理完成；
 * 3) 关闭数据库与缓存连接；
 * 4) 退出进程。
 * 超时兜底：若在途请求长时间未结束，强制退出，避免僵死。
 */
const shutdown = async (signal: string) => {
  if (shuttingDown) return;
  shuttingDown = true;

  console.log(`收到 ${signal} 信号，开始优雅停机...`);

  // 超时兜底：最多等待 10s。
  const forceTimer = setTimeout(() => {
    console.error('优雅停机超时，强制退出');
    process.exit(1);
  }, 10000);
  forceTimer.unref();

  try {
    // 1) 停止接收新请求并等待在途请求 drain 完成。
    if (server) {
      await new Promise<void>((resolve, reject) => {
        server!.close((err) => (err ? reject(err) : resolve()));
      });
      console.log('HTTP 服务器已停止接收新请求，在途请求已处理完成');
    }

    // 2) 关闭数据库与缓存连接。
    await Promise.allSettled([disconnectDatabase(), disconnectRedis()]);

    clearTimeout(forceTimer);
    console.log('优雅停机完成，进程退出');
    process.exit(0);
  } catch (error) {
    console.error('优雅停机过程中出错:', error);
    clearTimeout(forceTimer);
    process.exit(1);
  }
};

process.on('SIGTERM', () => {
  void shutdown('SIGTERM');
});

process.on('SIGINT', () => {
  void shutdown('SIGINT');
});

startServer().catch((error) => {
  console.error('服务器启动失败:', error);
  process.exit(1);
});
